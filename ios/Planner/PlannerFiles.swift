import Foundation

actor PlannerFiles {
    let directory: URL
    private let widgetDirectory: URL?
    private let onWidgetChange: @Sendable () -> Void

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
         widgetDirectory: URL? = nil, onWidgetChange: @escaping @Sendable () -> Void = {}) {
        self.directory = directory
        self.widgetDirectory = widgetDirectory
        self.onWidgetChange = onWidgetChange
    }

    private var plan: URL { directory.appendingPathComponent("planner-v1.json") }
    private var backup: URL { directory.appendingPathComponent("planner-v1.backup.json") }

    func preserveBeforeUpgrade() throws {
        let original = directory.appendingPathComponent("planner-v1.pre-rolling.json")
        if !FileManager.default.fileExists(atPath: original.path) {
            try Data(contentsOf: plan).write(to: original, options: .atomic)
        }
    }

    func read() throws -> String? {
        let json: String?
        do { json = try String(contentsOf: plan, encoding: .utf8) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { json = nil }
        publishWidget(json)
        return json
    }

    func write(_ json: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let existing = try? Data(contentsOf: plan), !existing.isEmpty {
            try? existing.write(to: backup, options: .atomic)
        }
        try Data(json.utf8).write(to: plan, options: .atomic)
        publishWidget(json)
    }

    private func publishWidget(_ json: String?) {
        guard let widgetDirectory else { return }
        do {
            if try PlannerWidgetStore.publish(json, to: widgetDirectory) { onWidgetChange() }
        } catch {
            // A widget-cache failure must not turn a successful planner save into a failed edit.
            // Every later read/write retries publishing, including the next app launch.
            NSLog("Planner widget sync failed: %@", error.localizedDescription)
        }
    }
}
