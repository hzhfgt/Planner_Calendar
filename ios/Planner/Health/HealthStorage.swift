import Foundation
import Security

actor HealthFiles {
    let directory: URL

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) {
        self.directory = directory
    }

    private var dataURL: URL { directory.appendingPathComponent("health-v1.json") }
    private var backupURL: URL { directory.appendingPathComponent("health-v1.backup.json") }
    private var photosDirectory: URL { directory.appendingPathComponent("health-photos", isDirectory: true) }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    func read() throws -> HealthData {
        let raw: Data
        do {
            raw = try Data(contentsOf: dataURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .empty
        }
        return try Self.decoder.decode(HealthData.self, from: raw).validated()
    }

    func write(_ data: HealthData) throws {
        let clean = try data.validated()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let existing = try? Data(contentsOf: dataURL), !existing.isEmpty {
            try? existing.write(to: backupURL, options: .atomic)
        }
        let encoded = try Self.encoder.encode(clean)
        try encoded.write(to: dataURL, options: .atomic)
    }

    func savePhoto(_ jpegData: Data, id: String) throws -> String {
        try FileManager.default.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
        let filename = "\(id).jpg"
        let target = photosDirectory.appendingPathComponent(filename)
        try jpegData.write(to: target, options: .atomic)
        return filename
    }

    func photoURL(for filename: String) -> URL {
        photosDirectory.appendingPathComponent(URL(fileURLWithPath: filename).lastPathComponent)
    }

    func readPhotoData(filename: String) -> Data? {
        try? Data(contentsOf: photoURL(for: filename))
    }

    func deletePhoto(filename: String) {
        try? FileManager.default.removeItem(at: photoURL(for: filename))
    }

    func savePhotoData(_ data: Data, filename: String) throws {
        guard !data.isEmpty else { return }
        let safeName = URL(fileURLWithPath: filename).lastPathComponent
        guard !safeName.isEmpty, !safeName.hasPrefix(".") else { return }
        try FileManager.default.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
        let target = photosDirectory.appendingPathComponent(safeName)
        try data.write(to: target, options: .atomic)
    }

    func listPhotoFilenames() -> Set<String> {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: photosDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var names = Set<String>()
        for url in entries {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true, (values?.fileSize ?? 0) > 0 {
                names.insert(url.lastPathComponent)
            }
        }
        return names
    }

    func readPhotos(for meals: [MealEntry]) -> [String: Data] {
        var result: [String: Data] = [:]
        for meal in meals {
            guard let filename = meal.photoFilename else { continue }
            let safeName = URL(fileURLWithPath: filename).lastPathComponent
            guard !safeName.isEmpty, result[safeName] == nil else { continue }
            if let data = readPhotoData(filename: safeName), !data.isEmpty {
                result[safeName] = data
            }
        }
        return result
    }

    func exportJSON(_ data: HealthData) throws -> Data {
        let clean = try data.validated()
        return try Self.encoder.encode(clean)
    }

    func decodeBackup(_ rawData: Data) throws -> HealthData {
        let limit = 10 * 1024 * 1024
        guard rawData.count <= limit else { throw HealthError.invalidData }
        do {
            return try Self.decoder.decode(HealthData.self, from: rawData).validated()
        } catch {
            throw HealthError.invalidData
        }
    }
}

enum HealthKeychain {
    private static let service = "com.personal.shiguangplanner.health"
    private static let account = "openai-compatible-api-key"

    static func readAPIKey() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return ""
        }
        return value
    }

    static func saveAPIKey(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(addQuery as CFDictionary, nil)
    }
}
