import Foundation
import zlib

enum BackupZipError: LocalizedError, Equatable {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case corruptedEntry(String)
    case archiveTooLarge
    case tooManyEntries
    case unsafePath(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "备份文件不是有效的 ZIP 压缩包。"
        case .unsupportedCompression(let method):
            return "备份压缩包使用了不支持的压缩方式（\(method)）。"
        case .corruptedEntry(let name):
            return "备份压缩包内容已损坏：\(name)"
        case .archiveTooLarge:
            return "备份文件超出允许的大小限制。"
        case .tooManyEntries:
            return "备份压缩包包含过多文件。"
        case .unsafePath(let path):
            return "备份压缩包包含非法文件路径：\(path)"
        }
    }
}

struct BackupZipEntry: Equatable {
    let path: String
    let data: Data
}

struct BackupZipLimits {
    var maxArchiveBytes: Int = 250 * 1024 * 1024
    var maxTotalUncompressedBytes: Int = 250 * 1024 * 1024
    var maxEntryUncompressedBytes: Int = 25 * 1024 * 1024
    var maxEntries: Int = 5_000

    static let `default` = BackupZipLimits()
}

/// Zero-dependency PKZIP reader/writer backed by system zlib (STORE + DEFLATE).
enum BackupZipArchive {
    private static let localHeaderSig: UInt32 = 0x0403_4B50
    private static let centralHeaderSig: UInt32 = 0x0201_4B50
    private static let eocdSig: UInt32 = 0x0605_4B50
    private static let utf8Flag: UInt16 = 0x0800
    private static let methodStore: UInt16 = 0
    private static let methodDeflate: UInt16 = 8

    static func isZipData(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b0 = data[data.startIndex]
        let b1 = data[data.index(data.startIndex, offsetBy: 1)]
        let b2 = data[data.index(data.startIndex, offsetBy: 2)]
        let b3 = data[data.index(data.startIndex, offsetBy: 3)]
        // PK\x03\x04 (normal zip) or PK\x05\x06 (empty zip)
        return b0 == 0x50 && b1 == 0x4B && ((b2 == 0x03 && b3 == 0x04) || (b2 == 0x05 && b3 == 0x06))
    }

    static func encode(entries: [BackupZipEntry], timestamp: Date = Date()) throws -> Data {
        let (dosTime, dosDate) = dosDateTime(from: timestamp)
        var output = Data()
        var centralDirectory = Data()
        var entryCount: UInt16 = 0

        for entry in entries {
            let cleanPath = try sanitizeWritePath(entry.path)
            let nameData = Data(cleanPath.utf8)
            guard nameData.count <= Int(UInt16.max) else {
                throw BackupZipError.unsafePath(entry.path)
            }
            guard entry.data.count <= Int(UInt32.max),
                  output.count <= Int(UInt32.max),
                  entryCount < UInt16.max else {
                throw BackupZipError.archiveTooLarge
            }

            let crc = computeCRC32(entry.data)
            let uncompressedSize = UInt32(entry.data.count)
            let shouldTryDeflate = !isAlreadyCompressed(cleanPath) && entry.data.count >= 64
            let method: UInt16
            let payload: Data
            if shouldTryDeflate, let deflated = rawDeflate(entry.data), deflated.count < entry.data.count {
                method = methodDeflate
                payload = deflated
            } else {
                method = methodStore
                payload = entry.data
            }

            guard payload.count <= Int(UInt32.max) else {
                throw BackupZipError.archiveTooLarge
            }
            let compressedSize = UInt32(payload.count)
            let localHeaderOffset = UInt32(output.count)

            // Local file header
            output.appendLE(localHeaderSig)
            output.appendLE(UInt16(20)) // version needed to extract (2.0)
            output.appendLE(utf8Flag)
            output.appendLE(method)
            output.appendLE(dosTime)
            output.appendLE(dosDate)
            output.appendLE(crc)
            output.appendLE(compressedSize)
            output.appendLE(uncompressedSize)
            output.appendLE(UInt16(nameData.count))
            output.appendLE(UInt16(0)) // extra field length
            output.append(nameData)
            output.append(payload)

            // Central directory header
            centralDirectory.appendLE(centralHeaderSig)
            centralDirectory.appendLE(UInt16(0x0314)) // Unix / PKZIP 2.0
            centralDirectory.appendLE(UInt16(20))     // version needed
            centralDirectory.appendLE(utf8Flag)
            centralDirectory.appendLE(method)
            centralDirectory.appendLE(dosTime)
            centralDirectory.appendLE(dosDate)
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(compressedSize)
            centralDirectory.appendLE(uncompressedSize)
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0)) // extra length
            centralDirectory.appendLE(UInt16(0)) // comment length
            centralDirectory.appendLE(UInt16(0)) // disk number start
            centralDirectory.appendLE(UInt16(0)) // internal attrs
            centralDirectory.appendLE(UInt32(0o100644 << 16)) // external attrs (regular file)
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(nameData)

            entryCount &+= 1
        }

        guard output.count <= Int(UInt32.max), centralDirectory.count <= Int(UInt32.max) else {
            throw BackupZipError.archiveTooLarge
        }
        let cdOffset = UInt32(output.count)
        let cdSize = UInt32(centralDirectory.count)
        output.append(centralDirectory)

        // End of central directory record
        output.appendLE(eocdSig)
        output.appendLE(UInt16(0)) // disk number
        output.appendLE(UInt16(0)) // cd start disk
        output.appendLE(entryCount)
        output.appendLE(entryCount)
        output.appendLE(cdSize)
        output.appendLE(cdOffset)
        output.appendLE(UInt16(0)) // comment length

        return output
    }

    static func decode(data: Data, limits: BackupZipLimits = .default) throws -> [BackupZipEntry] {
        guard data.count <= limits.maxArchiveBytes else {
            throw BackupZipError.archiveTooLarge
        }
        guard data.count >= 22 else {
            throw BackupZipError.invalidArchive
        }

        guard let eocdOffset = findEOCDOffset(in: data) else {
            throw BackupZipError.invalidArchive
        }

        let totalEntries = Int(data.readUInt16LE(at: eocdOffset + 10))
        let cdSize = Int(data.readUInt32LE(at: eocdOffset + 12))
        let cdOffset = Int(data.readUInt32LE(at: eocdOffset + 16))

        guard totalEntries <= limits.maxEntries else {
            throw BackupZipError.tooManyEntries
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= eocdOffset else {
            throw BackupZipError.invalidArchive
        }

        var cursor = cdOffset
        var totalUncompressed = 0
        var results: [BackupZipEntry] = []

        for _ in 0..<totalEntries {
            guard cursor + 46 <= cdOffset + cdSize,
                  data.readUInt32LE(at: cursor) == centralHeaderSig else {
                throw BackupZipError.invalidArchive
            }

            let method = data.readUInt16LE(at: cursor + 10)
            let expectedCRC = data.readUInt32LE(at: cursor + 16)
            let compressedSize = Int(data.readUInt32LE(at: cursor + 20))
            let uncompressedSize = Int(data.readUInt32LE(at: cursor + 24))
            let nameLen = Int(data.readUInt16LE(at: cursor + 28))
            let extraLen = Int(data.readUInt16LE(at: cursor + 30))
            let commentLen = Int(data.readUInt16LE(at: cursor + 32))
            let localOffset = Int(data.readUInt32LE(at: cursor + 42))

            let nameStart = cursor + 46
            let nextCursor = nameStart + nameLen + extraLen + commentLen
            guard nextCursor <= cdOffset + cdSize else {
                throw BackupZipError.invalidArchive
            }

            let nameSlice = data.subdata(in: nameStart..<(nameStart + nameLen))
            guard let rawName = String(data: nameSlice, encoding: .utf8) else {
                throw BackupZipError.invalidArchive
            }
            cursor = nextCursor

            // Skip directories and macOS Finder metadata artifacts.
            if rawName.hasSuffix("/") || shouldIgnoreMetadataPath(rawName) {
                continue
            }

            let cleanName = try sanitizeReadPath(rawName)
            guard uncompressedSize >= 0, compressedSize >= 0,
                  uncompressedSize <= limits.maxEntryUncompressedBytes else {
                throw BackupZipError.archiveTooLarge
            }
            totalUncompressed += uncompressedSize
            guard totalUncompressed <= limits.maxTotalUncompressedBytes else {
                throw BackupZipError.archiveTooLarge
            }

            // Parse local file header
            guard localOffset >= 0, localOffset + 30 <= data.count,
                  data.readUInt32LE(at: localOffset) == localHeaderSig else {
                throw BackupZipError.corruptedEntry(cleanName)
            }
            let localNameLen = Int(data.readUInt16LE(at: localOffset + 26))
            let localExtraLen = Int(data.readUInt16LE(at: localOffset + 28))
            let payloadStart = localOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compressedSize
            guard payloadStart >= 0, payloadEnd <= data.count else {
                throw BackupZipError.corruptedEntry(cleanName)
            }

            let compressedSlice = data.subdata(in: payloadStart..<payloadEnd)
            let content: Data
            switch method {
            case methodStore:
                guard compressedSlice.count == uncompressedSize else {
                    throw BackupZipError.corruptedEntry(cleanName)
                }
                content = compressedSlice
            case methodDeflate:
                guard let inflated = rawInflate(
                    compressedSlice,
                    expectedSize: uncompressedSize,
                    maxSize: limits.maxEntryUncompressedBytes
                ) else {
                    throw BackupZipError.corruptedEntry(cleanName)
                }
                content = inflated
            default:
                throw BackupZipError.unsupportedCompression(method)
            }

            guard content.count == uncompressedSize, computeCRC32(content) == expectedCRC else {
                throw BackupZipError.corruptedEntry(cleanName)
            }

            results.append(BackupZipEntry(path: cleanName, data: content))
        }

        return stripSharedRootDirectoryIfNeeded(results)
    }

    // MARK: - Helpers

    private static func findEOCDOffset(in data: Data) -> Int? {
        let minOffset = max(0, data.count - 22 - Int(UInt16.max))
        let maxOffset = data.count - 22
        guard maxOffset >= minOffset else { return nil }
        for offset in stride(from: maxOffset, through: minOffset, by: -1) {
            if data.readUInt32LE(at: offset) == eocdSig {
                let commentLen = Int(data.readUInt16LE(at: offset + 20))
                if offset + 22 + commentLen == data.count {
                    return offset
                }
            }
        }
        return nil
    }

    private static func shouldIgnoreMetadataPath(_ path: String) -> Bool {
        let components = path.split(separator: "/")
        if components.first == "__MACOSX" { return true }
        if let last = components.last, last == ".DS_Store" || last.hasPrefix("._") {
            return true
        }
        return false
    }

    private static func sanitizeWritePath(_ path: String) throws -> String {
        try sanitizeReadPath(path)
    }

    private static func sanitizeReadPath(_ raw: String) throws -> String {
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        guard !normalized.isEmpty, !normalized.hasPrefix("/"), !normalized.contains("\0") else {
            throw BackupZipError.unsafePath(raw)
        }
        let parts = normalized.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { throw BackupZipError.unsafePath(raw) }
        for part in parts {
            if part.isEmpty || part == "." || part == ".." {
                throw BackupZipError.unsafePath(raw)
            }
        }
        return parts.joined(separator: "/")
    }

    /// If a user re-zipped a folder on macOS (e.g. `backup-folder/planner-v1.json`), strip the single outer folder.
    private static func stripSharedRootDirectoryIfNeeded(_ entries: [BackupZipEntry]) -> [BackupZipEntry] {
        guard !entries.isEmpty else { return entries }
        let knownRootFiles: Set<String> = ["manifest.json", "planner-v1.json", "health-v1.json"]
        if entries.contains(where: { knownRootFiles.contains($0.path) }) {
            return entries
        }
        let firstSegments = entries.compactMap { entry -> Substring? in
            let parts = entry.path.split(separator: "/", maxSplits: 1)
            return parts.count == 2 ? parts[0] : nil
        }
        guard firstSegments.count == entries.count,
              let shared = firstSegments.first,
              firstSegments.allSatisfy({ $0 == shared }) else {
            return entries
        }
        let prefix = String(shared) + "/"
        return entries.map { entry in
            BackupZipEntry(path: String(entry.path.dropFirst(prefix.count)), data: entry.data)
        }
    }

    private static func isAlreadyCompressed(_ path: String) -> Bool {
        let lower = path.lowercased()
        return lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
            || lower.hasSuffix(".png") || lower.hasSuffix(".webp") || lower.hasSuffix(".heic")
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        guard !data.isEmpty else { return 0 }
        return data.withUnsafeBytes { rawBuffer -> UInt32 in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            let crc = zlib.crc32(0, base, uInt(data.count))
            return UInt32(truncatingIfNeeded: crc)
        }
    }

    private static func rawDeflate(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            -MAX_WBITS,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { return nil }
        defer { deflateEnd(&stream) }

        var output = Data()
        let chunkSize = 16_384
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let status: Int32 = input.withUnsafeBytes { rawInput in
            guard let inBase = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer(mutating: inBase)
            stream.avail_in = uInt(input.count)

            var result: Int32 = Z_OK
            repeat {
                let produced: Int = buffer.withUnsafeMutableBytes { rawOut in
                    guard let outBase = rawOut.bindMemory(to: Bytef.self).baseAddress else { return -1 }
                    stream.next_out = outBase
                    stream.avail_out = uInt(chunkSize)
                    result = deflate(&stream, Z_FINISH)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced < 0 { return Z_STREAM_ERROR }
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
            } while result == Z_OK
            return result
        }

        return status == Z_STREAM_END ? output : nil
    }

    private static func rawInflate(_ input: Data, expectedSize: Int, maxSize: Int) -> Data? {
        if expectedSize == 0 && input.isEmpty { return Data() }
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            -MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        let limit = min(expectedSize, maxSize)
        var output = Data()
        output.reserveCapacity(limit)
        let chunkSize = 16_384
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let status: Int32 = input.withUnsafeBytes { rawInput in
            guard let inBase = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer(mutating: inBase)
            stream.avail_in = uInt(input.count)

            var result: Int32 = Z_OK
            repeat {
                let produced: Int = buffer.withUnsafeMutableBytes { rawOut in
                    guard let outBase = rawOut.bindMemory(to: Bytef.self).baseAddress else { return -1 }
                    stream.next_out = outBase
                    stream.avail_out = uInt(chunkSize)
                    result = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced < 0 { return Z_STREAM_ERROR }
                if produced > 0 {
                    if output.count + produced > maxSize {
                        return Z_BUF_ERROR
                    }
                    output.append(buffer, count: produced)
                }
            } while result == Z_OK
            return result
        }

        return status == Z_STREAM_END ? output : nil
    }

    private static func dosDateTime(from date: Date) -> (time: UInt16, date: UInt16) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, c.year ?? 2026))
        let month = max(1, min(12, c.month ?? 1))
        let day = max(1, min(31, c.day ?? 1))
        let hour = max(0, min(23, c.hour ?? 0))
        let minute = max(0, min(59, c.minute ?? 0))
        let second = max(0, min(59, c.second ?? 0))
        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        let i0 = index(startIndex, offsetBy: offset)
        let i1 = index(startIndex, offsetBy: offset + 1)
        return UInt16(self[i0]) | (UInt16(self[i1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        let i0 = index(startIndex, offsetBy: offset)
        let i1 = index(startIndex, offsetBy: offset + 1)
        let i2 = index(startIndex, offsetBy: offset + 2)
        let i3 = index(startIndex, offsetBy: offset + 3)
        return UInt32(self[i0])
            | (UInt32(self[i1]) << 8)
            | (UInt32(self[i2]) << 16)
            | (UInt32(self[i3]) << 24)
    }
}
