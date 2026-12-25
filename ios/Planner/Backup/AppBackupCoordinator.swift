import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct BackupArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct PreparedBackupExport {
    let document: BackupArchiveDocument
    let defaultFilename: String
    let photoCount: Int
}

@MainActor
final class AppBackupCoordinator: ObservableObject {
    let plannerStore: PlannerStore
    let healthStore: HealthStore

    @Published private(set) var isBusy = false

    init(plannerStore: PlannerStore, healthStore: HealthStore) {
        self.plannerStore = plannerStore
        self.healthStore = healthStore
    }

    func prepareFullExport() async throws -> PreparedBackupExport {
        isBusy = true
        defer { isBusy = false }

        try await plannerStore.ensureLoadedAndFlushed()
        try await healthStore.ensureLoadedFromDisk()

        let plannerSnapshot = plannerStore.data
        let healthSnapshot = healthStore.data
        let photos = await healthStore.readAllMealPhotos()
        let exportedAt = Date()
        let filename = AppBackupService.defaultBackupFilename(for: exportedAt)

        let archiveData = try await Task.detached(priority: .userInitiated) {
            try AppBackupService.createArchive(
                planner: plannerSnapshot,
                health: healthSnapshot,
                photos: photos,
                exportedAt: exportedAt
            )
        }.value

        return PreparedBackupExport(
            document: BackupArchiveDocument(data: archiveData),
            defaultFilename: filename,
            photoCount: photos.count
        )
    }

    func prepareMergeImport(from url: URL) async throws -> AppBackupMergePlan {
        isBusy = true
        defer { isBusy = false }

        let rawData: Data
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            if let fileSize = values?.fileSize, fileSize > BackupZipLimits.default.maxArchiveBytes {
                throw AppBackupError.fileTooLarge
            }
            rawData = try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch let error as AppBackupError {
            throw error
        } catch {
            throw AppBackupError.invalidData
        }

        try await plannerStore.ensureLoadedAndFlushed()
        try await healthStore.ensureLoadedFromDisk()

        let currentPlanner = plannerStore.data
        let currentHealth = healthStore.data
        let existingPhotos = await healthStore.existingPhotoFilenames()
        let now = Date()

        return try await Task.detached(priority: .userInitiated) {
            let payload = try AppBackupService.decodeBackup(data: rawData)
            return try AppBackupService.planMerge(
                payload: payload,
                currentPlanner: currentPlanner,
                currentHealth: currentHealth,
                existingPhotoFilenames: existingPhotos,
                now: now
            )
        }.value
    }

    func commitMerge(_ plan: AppBackupMergePlan) async throws {
        isBusy = true
        defer { isBusy = false }

        if let original = plan.originalPlanner, original != plannerStore.data {
            throw AppBackupError.stalePreview
        }
        if let original = plan.originalHealth, original != healthStore.data {
            throw AppBackupError.stalePreview
        }
        if let mergedPlanner = plan.mergedPlanner {
            try await plannerStore.applyMergedBackup(mergedPlanner)
        }
        if let mergedHealth = plan.mergedHealth {
            try await healthStore.applyMergedBackup(mergedHealth, photosToWrite: plan.photosToWrite)
        }
    }
}
