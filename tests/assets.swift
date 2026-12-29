import Foundation

typealias Record = [String: Any]

func check(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

let projectURL = URL(fileURLWithPath: "ios/Planner.xcodeproj/project.pbxproj")
let project = try PropertyListSerialization.propertyList(from: Data(contentsOf: projectURL), format: nil)
guard let objects = (project as? Record)?["objects"] as? [String: Record] else {
    fatalError("Cannot read Xcode project objects")
}
let catalog = "Shared/Assets.xcassets"
let folder = URL(fileURLWithPath: "ios/\(catalog)/GoalBackdrop.imageset", isDirectory: true)
let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("Contents.json")))
let images = (manifest as? Record)?["images"] as? [Record] ?? []
check(images.contains { $0["idiom"] as? String == "universal" && $0["filename"] as? String == "GoalBackdrop.png" },
      "Missing universal GoalBackdrop image")
let png = try Data(contentsOf: folder.appendingPathComponent("GoalBackdrop.png"))
check(png.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), "Invalid GoalBackdrop PNG")

for name in ["Planner", "PlannerWidget"] {
    let target = objects.values.first { $0["isa"] as? String == "PBXNativeTarget" && $0["name"] as? String == name }
    let phases = (target?["buildPhases"] as? [String] ?? []).compactMap { objects[$0] }
    let resources = phases.first { $0["isa"] as? String == "PBXResourcesBuildPhase" }
    let paths = (resources?["files"] as? [String] ?? [])
        .compactMap { objects[$0]?["fileRef"] as? String }
        .compactMap { objects[$0]?["path"] as? String }
    check(paths.contains(catalog), "\(name) must compile the shared asset catalog")
}

func checkBundle(_ bundle: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = ["assetutil", "--info", bundle.appendingPathComponent("Assets.car").path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    check(process.terminationStatus == 0, "Cannot inspect \(bundle.path)")
    let assets = try JSONSerialization.jsonObject(with: data) as? [Record] ?? []
    check(assets.contains {
        $0["Name"] as? String == "GoalBackdrop" && ($0["PixelWidth"] as? Int ?? 0) > 0 && ($0["PixelHeight"] as? Int ?? 0) > 0
    }, "Missing compiled GoalBackdrop in \(bundle.lastPathComponent)")
}

if let path = CommandLine.arguments.dropFirst().first {
    let app = URL(fileURLWithPath: path, isDirectory: true)
    try checkBundle(app)
    try checkBundle(app.appendingPathComponent("PlugIns/PlannerWidget.appex"))
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path) {
        check(!file.hasSuffix(".html") && !file.hasSuffix(".js"), "Unexpected bundled resource: \(file)")
    }
} else if let path = ProcessInfo.processInfo.environment["PLANNER_WIDGET_BUNDLE"] {
    try checkBundle(URL(fileURLWithPath: path, isDirectory: true))
}
print("Shared GoalBackdrop asset checks passed")
