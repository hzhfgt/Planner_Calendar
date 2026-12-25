// Run on macOS with:
//   swiftc -lz ios/Planner/PlannerUI/PlannerModels.swift ios/Planner/Health/HealthModels.swift \
//     ios/Planner/Health/HealthStorage.swift ios/Planner/PlannerFiles.swift \
//     ios/Shared/PlannerWidgetData.swift ios/Planner/Backup/BackupZipArchive.swift \
//     ios/Planner/Backup/AppBackupService.swift tests/backup-archive.swift -o /tmp/backup-archive-tests
import Foundation

private func expect(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

@main
private enum BackupArchiveTests {
    static func main() async throws {
        let cal = PlannerCalendar.gregorian(timeZone: TimeZone(identifier: "Asia/Shanghai")!)
        var checks = 0
        func check(_ cond: Bool, _ msg: String) {
            expect(cond, msg)
            checks += 1
        }

        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("backup-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

        // 1. Build a rich source dataset with planner + health + 2 meal photos.
        let photo1 = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10] + Array(repeating: UInt8(0xAB), count: 2048) + [0xFF, 0xD9])
        let photo2 = Data([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x12] + Array(repeating: UInt8(0xCD), count: 4096) + [0xFF, 0xD9])

        let incomingPlanner = try PlannerData(
            goals: [
                .init(id: "g-shared", title: "旧标题", note: "补充备注内容", progress: 100, hy: 2026, hh: 1),
                .init(id: "g-new", title: "跑完半马", note: "12月完成", progress: 40, hy: 2026, hh: 1),
            ],
            weeks: [
                "2026-W48": .init(goals: [
                    .init(id: "wg-1", text: "旧版文案", done: false),
                    .init(id: "wg-2", text: "导入新增周目标", done: true),
                ]),
                "2026-W49": .init(goals: [
                    .init(id: "wg-3", text: "下周计划", done: false),
                ]),
            ],
            days: [
                "2026-11-27": .init(mit: "备份里的当日焦点（不应覆盖本地）"),
                "2026-11-28": .init(mit: "备份补齐的次日焦点"),
            ],
            todosWeek: [
                "2026-W48": [
                    .init(id: "tw-1", text: "本地已有待办", done: false),
                    .init(id: "tw-2", text: "备份新增周待办", done: false),
                    // Intentional cross-bucket ID collision with local todosLong ("tl-collide")
                    .init(id: "tl-collide", text: "跨集合ID冲突待办", done: false),
                ],
            ],
            todosLong: [
                .init(id: "tl-new", text: "备份新增长期事项", done: false),
            ],
            todosDay: [
                "2026-11-27": .init(
                    items: [
                        // Same habit issued on another device with different UUID and done=true
                        .init(id: "other-device-habit-id", text: "喝水", done: true),
                        .init(id: "day-extra", text: "拉伸", done: false),
                    ],
                    issued: ["r-water", "r-stretch"]
                ),
                "2026-11-26": .init(
                    items: [.init(id: "past-1", text: "喝水", done: true)],
                    issued: ["r-water"]
                ),
            ],
            recurringTodos: [
                .init(id: "r-water", text: "喝水", frequency: .daily, start: "2026-11-01"),
                .init(id: "r-stretch", text: "拉伸", frequency: .weekdays, start: "2026-11-01"),
            ]
        ).validated(calendar: cal)

        let incomingHealth = try HealthData(
            settings: HealthSettings(
                dailyCalorieLimit: 2100,
                ai: AIConfig(model: "google/gemini-2.5-flash", thinkingEffort: .low)
            ),
            weights: [
                WeightEntry(dateKey: "2026-11-25", weightKg: 70.5, updatedAt: Date(timeIntervalSince1970: 1000)),
                // Newer than local 2026-11-27 -> should update
                WeightEntry(dateKey: "2026-11-27", weightKg: 69.2, updatedAt: Date(timeIntervalSince1970: 5000)),
                // Older than local 2026-11-26 -> should NOT overwrite
                WeightEntry(dateKey: "2026-11-26", weightKg: 72.0, updatedAt: Date(timeIntervalSince1970: 1000)),
            ],
            meals: [
                MealEntry(
                    id: "meal-existing",
                    dateKey: "2026-11-27",
                    createdAt: Date(timeIntervalSince1970: 2000),
                    photoFilename: "meal-existing.jpg",
                    title: "旧名",
                    calories: 100,
                    status: .ready
                ),
                MealEntry(
                    id: "meal-new",
                    dateKey: "2026-11-27",
                    createdAt: Date(timeIntervalSince1970: 3000),
                    photoFilename: "meal-new.jpg",
                    title: "牛肉沙拉",
                    calories: 560,
                    proteinG: 40,
                    carbsG: 30,
                    fatG: 20,
                    items: [.init(name: "牛肉", calories: 360), .init(name: "沙拉", calories: 200)],
                    aiNote: "高蛋白",
                    status: .ready
                ),
                MealEntry(
                    id: "meal-analyzing",
                    dateKey: "2026-11-26",
                    createdAt: Date(timeIntervalSince1970: 1500),
                    title: "识别中…",
                    calories: 0,
                    status: .analyzing
                ),
            ],
            cachedSteps: [
                "2026-11-25": 9500,
                "2026-11-27": 12000, // Higher than local 8000 -> wins
                "2026-11-26": 3000,  // Lower than local 6000 -> local wins
            ]
        ).validated()

        let exportedAt = Date(timeIntervalSince1970: 1_764_240_000)
        let archiveData = try AppBackupService.createArchive(
            planner: incomingPlanner,
            health: incomingHealth,
            photos: [
                "meal-existing.jpg": photo1,
                "meal-new.jpg": photo2,
                "unreferenced-orphan.jpg": Data([1, 2, 3]), // Should NOT be packed
            ],
            exportedAt: exportedAt,
            calendar: cal
        )
        check(BackupZipArchive.isZipData(archiveData), "exported data starts with PKZIP signature")

        // Verify standard ZIP compatibility via system `unzip -t`
        let zipURL = scratch.appendingPathComponent("test-backup.zip")
        try archiveData.write(to: zipURL)
        let unzipProc = Process()
        unzipProc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzipProc.arguments = ["-t", zipURL.path]
        let pipe = Pipe()
        unzipProc.standardOutput = pipe
        unzipProc.standardError = pipe
        try unzipProc.run()
        unzipProc.waitUntilExit()
        check(unzipProc.terminationStatus == 0, "system `unzip -t` validates generated ZIP archive")

        // Decode archive and verify contents (orphan photo excluded, 2 referenced photos preserved byte-for-byte)
        let decoded = try AppBackupService.decodeBackup(data: archiveData, calendar: cal)
        check(decoded.kind == .fullBundle, "decoded kind is fullBundle")
        check(decoded.planner == incomingPlanner, "planner payload round-trips cleanly")
        check(decoded.health == incomingHealth, "health payload round-trips cleanly")
        check(decoded.photos.count == 2, "only referenced photos are packed (orphan omitted)")
        check(decoded.photos["meal-existing.jpg"] == photo1, "photo1 bytes preserved")
        check(decoded.photos["meal-new.jpg"] == photo2, "photo2 bytes preserved")

        // 2. Test merging into non-empty local state
        let localPlanner = try PlannerData(
            goals: [
                .init(id: "g-shared", title: "本地最新标题", note: "", progress: 0, hy: 2026, hh: 1),
            ],
            weeks: [
                "2026-W48": .init(goals: [.init(id: "wg-1", text: "本地最新周目标", done: true)]),
            ],
            days: [
                "2026-11-27": .init(mit: "本地今日焦点"),
            ],
            todosWeek: [
                "2026-W48": [.init(id: "tw-1", text: "本地已有待办", done: true)],
            ],
            todosLong: [
                .init(id: "tl-collide", text: "本地长期事项", done: false),
            ],
            todosDay: [
                "2026-11-27": .init(
                    items: [.init(id: "local-water-id", text: "喝水", done: false)],
                    issued: ["r-water"]
                ),
            ],
            recurringTodos: [
                .init(id: "r-water", text: "喝水", frequency: .daily, start: "2026-11-01"),
            ]
        ).validated(calendar: cal)

        let localHealth = try HealthData(
            settings: HealthSettings(
                dailyCalorieLimit: 1900,
                ai: AIConfig(model: "openai/gpt-4o-mini", thinkingEffort: .medium)
            ),
            weights: [
                WeightEntry(dateKey: "2026-11-26", weightKg: 69.9, updatedAt: Date(timeIntervalSince1970: 4000)),
                WeightEntry(dateKey: "2026-11-27", weightKg: 69.7, updatedAt: Date(timeIntervalSince1970: 2000)),
            ],
            meals: [
                // Existing meal missing photoFilename locally -> should backfill photoFilename & restore photo1
                MealEntry(
                    id: "meal-existing",
                    dateKey: "2026-11-27",
                    createdAt: Date(timeIntervalSince1970: 2000),
                    photoFilename: nil,
                    title: "本地修改后的标题",
                    calories: 480,
                    status: .ready
                ),
            ],
            cachedSteps: [
                "2026-11-26": 6000,
                "2026-11-27": 8000,
            ]
        ).validated()

        let nowNov27 = PlannerCalendar.date(fromDayKey: "2026-11-27", calendar: cal)!
        let plan = try AppBackupService.planMerge(
            payload: decoded,
            currentPlanner: localPlanner,
            currentHealth: localHealth,
            existingPhotoFilenames: [],
            now: nowNov27,
            calendar: cal
        )

        let mergedP = plan.mergedPlanner!
        check(mergedP.goals.count == 2, "half goals merged without duplicating shared id")
        check(mergedP.goals[0].title == "本地最新标题" && mergedP.goals[0].note == "补充备注内容", "local goal title wins while empty note backfilled")
        check(mergedP.weeks["2026-W48"]?.goals.map(\.text) == ["本地最新周目标", "导入新增周目标"], "week goals preserve local and append new")
        check(mergedP.weeks["2026-W49"]?.goals.count == 1, "new week added")
        check(mergedP.days["2026-11-27"]?.mit == "本地今日焦点", "existing day MIT preserved")
        check(mergedP.days["2026-11-28"]?.mit == "备份补齐的次日焦点", "missing day MIT added")
        check(mergedP.todosWeek["2026-W48"]?.count == 3, "weekly todos merged including cross-bucket id collision re-keyed")
        check(mergedP.todosLong.count == 2, "long todos merged")
        // Cross-device same-day habit deduplicated and done merged
        let nov27Habits = mergedP.todosDay["2026-11-27"]!
        check(nov27Habits.items.filter { $0.text == "喝水" }.count == 1, "same-day cross-device habit deduplicated")
        check(nov27Habits.items.first(where: { $0.text == "喝水" })?.done == true, "completed status merged for cross-device habit")
        check(nov27Habits.items.contains(where: { $0.text == "拉伸" }), "additional habit from backup merged")
        check(mergedP.todosDay["2026-11-26"]?.items.count == 1, "past day habit record added")
        check(mergedP.recurringTodos.count == 2, "recurring rules merged")

        let mergedH = plan.mergedHealth!
        check(mergedH.settings == localHealth.settings && !plan.healthSummary.adoptedSettings, "non-empty local health settings preserved")
        check(mergedH.weights.count == 3, "3 weight days after merge")
        check(mergedH.weights.first(where: { $0.dateKey == "2026-11-26" })?.weightKg == 69.9, "newer local weight kept")
        check(mergedH.weights.first(where: { $0.dateKey == "2026-11-27" })?.weightKg == 69.2, "newer incoming weight updated")
        check(mergedH.meals.count == 3, "meals merged by id")
        let existingMeal = mergedH.meals.first(where: { $0.id == "meal-existing" })!
        check(existingMeal.title == "本地修改后的标题" && existingMeal.calories == 480, "local meal fields preserved")
        check(existingMeal.photoFilename == "meal-existing.jpg", "missing photoFilename backfilled")
        let analyzingMeal = mergedH.meals.first(where: { $0.id == "meal-analyzing" })!
        check(analyzingMeal.status == .failed, "analyzing meal normalized to retryable failed state")
        check(mergedH.cachedSteps["2026-11-26"] == 6000 && mergedH.cachedSteps["2026-11-27"] == 12000 && mergedH.cachedSteps["2026-11-25"] == 9500, "steps take max per day")
        check(plan.photosToWrite.count == 2 && plan.photosToWrite["meal-existing.jpg"] == photo1 && plan.photosToWrite["meal-new.jpg"] == photo2, "both missing photos scheduled to write")

        // 3. Persist merged backup to disk + widget + photos, then verify idempotency on second import
        let appDir = scratch.appendingPathComponent("app-support")
        let widgetDir = scratch.appendingPathComponent("widget-group")
        let plannerFiles = PlannerFiles(directory: appDir, widgetDirectory: widgetDir)
        let healthFiles = HealthFiles(directory: appDir)

        for (filename, photoData) in plan.photosToWrite {
            try await healthFiles.savePhotoData(photoData, filename: filename)
        }
        let plannerJSON = String(decoding: try JSONEncoder().encode(mergedP), as: UTF8.self)
        try await plannerFiles.write(plannerJSON)
        try await healthFiles.write(mergedH)

        let savedPhotos = await healthFiles.listPhotoFilenames()
        check(savedPhotos == ["meal-existing.jpg", "meal-new.jpg"], "photos persisted to health-photos/")
        check(await healthFiles.readPhotoData(filename: "meal-new.jpg") == photo2, "restored photo readable from disk")
        let widgetSnapshot = try PlannerWidgetStore.read(from: widgetDir)
        check(widgetSnapshot.days["2026-11-28"]?.mit == "备份补齐的次日焦点", "widget snapshot synced after merge")

        // Re-import the exact same archive -> should produce zero changes (idempotent)
        let secondPlan = try AppBackupService.planMerge(
            payload: decoded,
            currentPlanner: mergedP,
            currentHealth: mergedH,
            existingPhotoFilenames: savedPhotos,
            now: nowNov27,
            calendar: cal
        )
        check(!secondPlan.hasAnyChange && secondPlan.photosToWrite.isEmpty, "re-importing same backup is idempotent")

        // The original week buckets and rolling order must both survive a new ZIP.
        var rolling = mergedP
        let afterMonday = nowNov27.addingTimeInterval(4 * 86400)
        rolling.insertTodo(.init(id: "monday", text: "跨周"), into: .recent, at: afterMonday)
        rolling.recentOrder = rolling.recentTodos(at: afterMonday).reversed().map(\.id)
        var healthWithSlot = mergedH
        healthWithSlot.meals[0].slot = "晚餐"
        let rollingArchive = try AppBackupService.createArchive(
            planner: rolling, health: healthWithSlot, photos: plan.photosToWrite, exportedAt: afterMonday, calendar: cal)
        let rollingPayload = try AppBackupService.decodeBackup(data: rollingArchive, calendar: cal)
        let restored = try AppBackupService.planMerge(
            payload: rollingPayload, currentPlanner: .empty, currentHealth: .empty,
            existingPhotoFilenames: [], now: afterMonday, calendar: cal)
        check(restored.mergedPlanner?.recentTodos(at: afterMonday) == rolling.recentTodos(at: afterMonday),
              "ZIP restores cross-week drag order and exact timestamps")
        check(restored.mergedPlanner?.history(completed: false, at: afterMonday.addingTimeInterval(604800)).map(\.id)
            == rolling.history(completed: false, at: afterMonday.addingTimeInterval(604800)).map(\.id),
              "ZIP preserves deadlines and historical tasks")
        check(restored.mergedHealth?.meals.first?.slot == "晚餐", "optional meal slot survives archive import")
        let repeated = try AppBackupService.mergePlanner(local: rolling, incoming: rollingPayload.planner!, now: afterMonday, calendar: cal)
        check(repeated.data.recentOrder == rolling.recentOrder && repeated.data.todosWeek == rolling.todosWeek,
              "repeated ZIP import does not reorder or renew tasks")

        // 4. Merging into blank/fresh install adopts incoming health settings
        let freshPlan = try AppBackupService.planMerge(
            payload: decoded,
            currentPlanner: .empty,
            currentHealth: .empty,
            existingPhotoFilenames: [],
            now: nowNov27,
            calendar: cal
        )
        check(freshPlan.mergedHealth?.settings == incomingHealth.settings && freshPlan.healthSummary.adoptedSettings, "blank install adopts incoming health settings")

        // 5. Legacy single-file JSON backups still decode and merge cleanly
        let legacyPlannerJSON = try JSONEncoder().encode(incomingPlanner)
        let legacyPlannerPayload = try AppBackupService.decodeBackup(data: legacyPlannerJSON, calendar: cal)
        check(legacyPlannerPayload.kind == .legacyPlannerJSON && legacyPlannerPayload.planner != nil && legacyPlannerPayload.health == nil, "legacy planner JSON detected")

        let healthEncoder = JSONEncoder()
        healthEncoder.dateEncodingStrategy = .iso8601
        let legacyHealthJSON = try healthEncoder.encode(incomingHealth)
        let legacyHealthPayload = try AppBackupService.decodeBackup(data: legacyHealthJSON, calendar: cal)
        check(legacyHealthPayload.kind == .legacyHealthJSON && legacyHealthPayload.health != nil && legacyHealthPayload.planner == nil, "legacy health JSON detected")

        // 6. Wrapped folder ZIP (re-zipped via Finder with top-level directory) decodes cleanly
        let wrappedEntries = [
            BackupZipEntry(path: "MyBackup/planner-v1.json", data: legacyPlannerJSON),
            BackupZipEntry(path: "MyBackup/health-v1.json", data: legacyHealthJSON),
            BackupZipEntry(path: "MyBackup/health-photos/meal-new.jpg", data: photo2),
        ]
        let wrappedZip = try BackupZipArchive.encode(entries: wrappedEntries)
        let wrappedDecoded = try AppBackupService.decodeBackup(data: wrappedZip, calendar: cal)
        check(wrappedDecoded.planner != nil && wrappedDecoded.health != nil && wrappedDecoded.photos["meal-new.jpg"] == photo2, "wrapped folder ZIP decoded cleanly")

        // 7. Security & corruption checks: corrupted byte fails CRC, path traversal rejected
        var corrupted = archiveData
        corrupted[corrupted.count / 2] ^= 0xFF
        do {
            _ = try AppBackupService.decodeBackup(data: corrupted, calendar: cal)
            expect(false, "corrupted zip should fail CRC check")
        } catch {
            checks += 1
        }

        do {
            _ = try BackupZipArchive.encode(entries: [BackupZipEntry(path: "../evil.jpg", data: Data([1]))])
            expect(false, "path traversal should be rejected")
        } catch {
            checks += 1
        }

        print("BackupArchiveTests passed: \(checks) checks.")
    }
}
