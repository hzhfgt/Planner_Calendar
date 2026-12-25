import Foundation

enum AppBackupError: LocalizedError, Equatable {
    case invalidData
    case fileTooLarge
    case unsupportedVersion(Int)
    case emptyBackup
    case stalePreview

    var errorDescription: String? {
        switch self {
        case .invalidData:
            return "备份文件格式不正确或已损坏，原数据未被修改。"
        case .fileTooLarge:
            return "备份文件超出允许的大小限制。"
        case .unsupportedVersion(let version):
            return "该备份文件版本（v\(version)）高于当前 App 支持的版本，请先更新 App。"
        case .emptyBackup:
            return "备份压缩包中未找到规划或健康数据。"
        case .stalePreview:
            return "预览后本地记录已变更，请重新选择备份以更新合并预览。"
        }
    }
}

enum AppBackupKind: String, Equatable {
    case fullBundle
    case legacyPlannerJSON
    case legacyHealthJSON

    var displayName: String {
        switch self {
        case .fullBundle: return "全量打包备份（ZIP）"
        case .legacyPlannerJSON: return "旧版规划备份（JSON）"
        case .legacyHealthJSON: return "旧版健康备份（JSON）"
        }
    }
}

struct AppBackupManifest: Codable, Equatable {
    static let currentFormat = "shiguang-planner-backup"
    static let currentVersion = 1

    var format: String
    var version: Int
    var exportedAt: Date
    var includesPlanner: Bool
    var includesHealth: Bool
    var photoCount: Int
}

struct DecodedBackupPayload: Equatable {
    let kind: AppBackupKind
    let exportedAt: Date?
    let planner: PlannerData?
    let health: HealthData?
    /// Keyed by sanitized photo filename (e.g. "<mealId>.jpg").
    let photos: [String: Data]
}

struct PlannerMergeSummary: Equatable {
    var addedHalfGoals: Int = 0
    var addedWeekGoals: Int = 0
    var addedDays: Int = 0
    var addedWeekTodos: Int = 0
    var addedLongTodos: Int = 0
    var addedDayHabits: Int = 0
    var addedRecurringRules: Int = 0

    var totalChanges: Int {
        addedHalfGoals + addedWeekGoals + addedDays + addedWeekTodos + addedLongTodos + addedDayHabits + addedRecurringRules
    }
}

struct HealthMergeSummary: Equatable {
    var addedWeights: Int = 0
    var updatedWeights: Int = 0
    var addedMeals: Int = 0
    var updatedStepsDays: Int = 0
    var restoredPhotos: Int = 0
    var adoptedSettings: Bool = false

    var totalChanges: Int {
        addedWeights + updatedWeights + addedMeals + updatedStepsDays + restoredPhotos + (adoptedSettings ? 1 : 0)
    }
}

struct AppBackupMergePlan: Equatable {
    let kind: AppBackupKind
    let exportedAt: Date?
    let originalPlanner: PlannerData?
    let originalHealth: HealthData?
    let mergedPlanner: PlannerData?
    let mergedHealth: HealthData?
    /// Only photos referenced by merged meals that are not already present on disk.
    let photosToWrite: [String: Data]
    let plannerSummary: PlannerMergeSummary
    let healthSummary: HealthMergeSummary

    var hasAnyChange: Bool {
        plannerSummary.totalChanges > 0 || healthSummary.totalChanges > 0
    }

    var previewDescription: String {
        var parts: [String] = []
        if plannerSummary.totalChanges > 0 {
            var items: [String] = []
            if plannerSummary.addedHalfGoals > 0 { items.append("\(plannerSummary.addedHalfGoals) 个半年目标") }
            if plannerSummary.addedWeekGoals > 0 { items.append("\(plannerSummary.addedWeekGoals) 条周目标") }
            if plannerSummary.addedDays > 0 { items.append("\(plannerSummary.addedDays) 天每日焦点") }
            let todoCount = plannerSummary.addedWeekTodos + plannerSummary.addedLongTodos
            if todoCount > 0 { items.append("\(todoCount) 条待办") }
            if plannerSummary.addedRecurringRules > 0 { items.append("\(plannerSummary.addedRecurringRules) 条习惯规则") }
            if plannerSummary.addedDayHabits > 0 { items.append("\(plannerSummary.addedDayHabits) 条习惯记录") }
            parts.append("规划新增：" + items.joined(separator: "、"))
        } else if mergedPlanner != nil {
            parts.append("规划：所有条目本地已存在")
        }

        if healthSummary.totalChanges > 0 {
            var items: [String] = []
            let weightCount = healthSummary.addedWeights + healthSummary.updatedWeights
            if weightCount > 0 { items.append("\(weightCount) 条体重") }
            if healthSummary.addedMeals > 0 { items.append("\(healthSummary.addedMeals) 条饮食记录") }
            if healthSummary.restoredPhotos > 0 { items.append("\(healthSummary.restoredPhotos) 张餐食照片") }
            if healthSummary.updatedStepsDays > 0 { items.append("\(healthSummary.updatedStepsDays) 天步数") }
            if healthSummary.adoptedSettings { items.append("健康目标与 AI 模型配置") }
            parts.append("健康合并：" + items.joined(separator: "、"))
        } else if mergedHealth != nil {
            parts.append("健康：所有记录与照片本地已存在")
        }

        let header = "来源：\(kind.displayName)"
        let footer = "合并导入仅补充新增与更新记录，不会删除本地已有数据。"
        return ([header] + parts + [footer]).joined(separator: "\n")
    }

    var completionToast: String {
        if !hasAnyChange {
            return "数据已是最新，无需新增"
        }
        var chunks: [String] = []
        if plannerSummary.totalChanges > 0 {
            chunks.append("规划 +\(plannerSummary.totalChanges)")
        }
        if healthSummary.addedMeals > 0 || healthSummary.addedWeights > 0 || healthSummary.updatedWeights > 0 {
            let count = healthSummary.addedMeals + healthSummary.addedWeights + healthSummary.updatedWeights
            chunks.append("健康 +\(count)")
        }
        if healthSummary.restoredPhotos > 0 {
            chunks.append("照片 +\(healthSummary.restoredPhotos)")
        }
        if chunks.isEmpty {
            return "合并导入完成"
        }
        return "合并成功（" + chunks.joined(separator: "，") + "）"
    }
}

enum AppBackupService {
    static let manifestFilename = "manifest.json"
    static let plannerFilename = "planner-v1.json"
    static let healthFilename = "health-v1.json"
    static let photosFolder = "health-photos"
    static let maxLegacyJSONBytes = 10 * 1024 * 1024
    static let allowedPhotoExtensions: Set<String> = ["jpg", "jpeg", "png"]

    private static let plannerEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let isoEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let plannerDecoder = JSONDecoder()

    private static let isoDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    static func defaultBackupFilename(for date: Date = Date(), calendar: Calendar = PlannerCalendar.gregorian()) -> String {
        "shiguang-backup-\(PlannerCalendar.dayKey(from: date, calendar: calendar))"
    }

    // MARK: - Full Bundle Export (ZIP)

    static func createArchive(
        planner: PlannerData,
        health: HealthData,
        photos: [String: Data],
        exportedAt: Date = Date(),
        calendar: Calendar = PlannerCalendar.gregorian()
    ) throws -> Data {
        let cleanPlanner = try planner.validated(calendar: calendar)
        let cleanHealth = try health.validated()

        // Collect all valid photos referenced by meals (deterministic order).
        var includedPhotos: [(filename: String, data: Data)] = []
        var seenFilenames = Set<String>()
        for meal in cleanHealth.meals {
            guard let rawName = meal.photoFilename else { continue }
            guard let safeName = sanitizedPhotoFilename(rawName),
                  !seenFilenames.contains(safeName),
                  let photoData = photos[safeName],
                  !photoData.isEmpty else {
                continue
            }
            seenFilenames.insert(safeName)
            includedPhotos.append((safeName, photoData))
        }
        includedPhotos.sort { $0.filename < $1.filename }

        let manifest = AppBackupManifest(
            format: AppBackupManifest.currentFormat,
            version: AppBackupManifest.currentVersion,
            exportedAt: exportedAt,
            includesPlanner: true,
            includesHealth: true,
            photoCount: includedPhotos.count
        )

        var entries: [BackupZipEntry] = [
            BackupZipEntry(path: manifestFilename, data: try isoEncoder.encode(manifest)),
            BackupZipEntry(path: plannerFilename, data: try plannerEncoder.encode(cleanPlanner)),
            BackupZipEntry(path: healthFilename, data: try isoEncoder.encode(cleanHealth)),
        ]
        for photo in includedPhotos {
            entries.append(BackupZipEntry(path: "\(photosFolder)/\(photo.filename)", data: photo.data))
        }

        return try BackupZipArchive.encode(entries: entries, timestamp: exportedAt)
    }

    // MARK: - Decode Full ZIP or Legacy JSON

    static func decodeBackup(
        data: Data,
        calendar: Calendar = PlannerCalendar.gregorian()
    ) throws -> DecodedBackupPayload {
        if BackupZipArchive.isZipData(data) {
            return try decodeZipBundle(data: data, calendar: calendar)
        }
        return try decodeLegacyJSON(data: data, calendar: calendar)
    }

    private static func decodeZipBundle(
        data: Data,
        calendar: Calendar
    ) throws -> DecodedBackupPayload {
        let entries: [BackupZipEntry]
        do {
            entries = try BackupZipArchive.decode(data: data)
        } catch let zipError as BackupZipError {
            if zipError == .archiveTooLarge {
                throw AppBackupError.fileTooLarge
            }
            throw AppBackupError.invalidData
        }

        var entryMap: [String: Data] = [:]
        var photos: [String: Data] = [:]
        for entry in entries {
            if entry.path.hasPrefix("\(photosFolder)/") {
                let sub = String(entry.path.dropFirst(photosFolder.count + 1))
                if !sub.contains("/"),
                   let safeName = sanitizedPhotoFilename(sub),
                   !entry.data.isEmpty {
                    photos[safeName] = entry.data
                }
            } else {
                entryMap[entry.path] = entry.data
            }
        }

        var exportedAt: Date?
        if let manifestData = entryMap[manifestFilename] {
            let manifest: AppBackupManifest
            do {
                manifest = try isoDecoder.decode(AppBackupManifest.self, from: manifestData)
            } catch {
                throw AppBackupError.invalidData
            }
            guard manifest.format == AppBackupManifest.currentFormat else {
                throw AppBackupError.invalidData
            }
            guard manifest.version <= AppBackupManifest.currentVersion else {
                throw AppBackupError.unsupportedVersion(manifest.version)
            }
            exportedAt = manifest.exportedAt
        }

        var planner: PlannerData?
        if let plannerData = entryMap[plannerFilename] {
            do {
                planner = try plannerDecoder.decode(PlannerData.self, from: plannerData).validated(calendar: calendar)
            } catch {
                throw AppBackupError.invalidData
            }
        }

        var health: HealthData?
        if let healthData = entryMap[healthFilename] {
            do {
                health = try isoDecoder.decode(HealthData.self, from: healthData).validated()
            } catch {
                throw AppBackupError.invalidData
            }
        }

        guard planner != nil || health != nil else {
            throw AppBackupError.emptyBackup
        }

        return DecodedBackupPayload(
            kind: .fullBundle,
            exportedAt: exportedAt,
            planner: planner,
            health: health,
            photos: photos
        )
    }

    private static func decodeLegacyJSON(
        data: Data,
        calendar: Calendar
    ) throws -> DecodedBackupPayload {
        guard data.count <= maxLegacyJSONBytes else {
            throw AppBackupError.fileTooLarge
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppBackupError.invalidData
        }

        // Legacy planner-v1.json has goals / weeks / days / todosWeek / todosLong.
        if root["goals"] != nil && root["weeks"] != nil && root["days"] != nil {
            do {
                let planner = try plannerDecoder.decode(PlannerData.self, from: data).validated(calendar: calendar)
                return DecodedBackupPayload(
                    kind: .legacyPlannerJSON,
                    exportedAt: nil,
                    planner: planner,
                    health: nil,
                    photos: [:]
                )
            } catch {
                throw AppBackupError.invalidData
            }
        }

        // Legacy health-v1.json has settings / weights / meals.
        if root["weights"] != nil && root["meals"] != nil {
            do {
                let health = try isoDecoder.decode(HealthData.self, from: data).validated()
                return DecodedBackupPayload(
                    kind: .legacyHealthJSON,
                    exportedAt: nil,
                    planner: nil,
                    health: health,
                    photos: [:]
                )
            } catch {
                throw AppBackupError.invalidData
            }
        }

        throw AppBackupError.invalidData
    }

    // MARK: - Merge Planning (Non-Destructive, Idempotent)

    static func planMerge(
        payload: DecodedBackupPayload,
        currentPlanner: PlannerData,
        currentHealth: HealthData,
        existingPhotoFilenames: Set<String>,
        now: Date = Date(),
        calendar: Calendar = PlannerCalendar.gregorian()
    ) throws -> AppBackupMergePlan {
        var mergedPlanner: PlannerData?
        var plannerSummary = PlannerMergeSummary()
        if let incomingPlanner = payload.planner {
            let result = try mergePlanner(
                local: currentPlanner,
                incoming: incomingPlanner,
                now: now,
                calendar: calendar
            )
            mergedPlanner = result.data
            plannerSummary = result.summary
        }

        var mergedHealth: HealthData?
        var healthSummary = HealthMergeSummary()
        var photosToWrite: [String: Data] = [:]
        if let incomingHealth = payload.health {
            let result = try mergeHealth(
                local: currentHealth,
                incoming: incomingHealth,
                incomingPhotos: payload.photos,
                existingPhotoFilenames: existingPhotoFilenames
            )
            mergedHealth = result.data
            healthSummary = result.summary
            photosToWrite = result.photosToWrite
        }

        return AppBackupMergePlan(
            kind: payload.kind,
            exportedAt: payload.exportedAt,
            originalPlanner: mergedPlanner == nil ? nil : currentPlanner,
            originalHealth: mergedHealth == nil ? nil : currentHealth,
            mergedPlanner: mergedPlanner,
            mergedHealth: mergedHealth,
            photosToWrite: photosToWrite,
            plannerSummary: plannerSummary,
            healthSummary: healthSummary
        )
    }

    static func mergePlanner(
        local: PlannerData,
        incoming: PlannerData,
        now: Date = Date(),
        calendar: Calendar = PlannerCalendar.gregorian()
    ) throws -> (data: PlannerData, summary: PlannerMergeSummary) {
        var out = try local.validated(calendar: calendar)
        let cleanIncoming = try incoming.validated(calendar: calendar)
        var summary = PlannerMergeSummary()

        // 1. Half-year goals: match by id (local wins on conflict, backfill empty note).
        var goalIndexById: [String: Int] = [:]
        for (idx, goal) in out.goals.enumerated() {
            goalIndexById[goal.id] = idx
        }
        for goal in cleanIncoming.goals {
            if let existingIdx = goalIndexById[goal.id] {
                if out.goals[existingIdx].note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !goal.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    out.goals[existingIdx].note = goal.note
                }
            } else {
                goalIndexById[goal.id] = out.goals.count
                out.goals.append(goal)
                summary.addedHalfGoals += 1
            }
        }

        // 2. Week goals: per-week id union (preserve local order).
        for weekKey in cleanIncoming.weeks.keys.sorted() {
            guard let incomingWeek = cleanIncoming.weeks[weekKey] else { continue }
            var localWeek = out.weeks[weekKey] ?? PlannerData.WeekPlan()
            var localIds = Set(localWeek.goals.map(\.id))
            var changed = false
            for goal in incomingWeek.goals where !localIds.contains(goal.id) {
                localIds.insert(goal.id)
                localWeek.goals.append(goal)
                summary.addedWeekGoals += 1
                changed = true
            }
            if changed || out.weeks[weekKey] == nil {
                if !localWeek.goals.isEmpty {
                    out.weeks[weekKey] = localWeek
                }
            }
        }

        // 3. Daily MIT: keep local non-empty MIT; backfill missing/empty days.
        for dayKey in cleanIncoming.days.keys.sorted() {
            guard let incomingDay = cleanIncoming.days[dayKey] else { continue }
            let incomingMIT = incomingDay.mit.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !incomingMIT.isEmpty else { continue }
            let localMIT = (out.days[dayKey]?.mit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if localMIT.isEmpty {
                out.days[dayKey] = incomingDay
                summary.addedDays += 1
            }
        }

        // Collect all globally used todo IDs across todosWeek, todosLong, todosDay (required by PlannerData.validated).
        var globalTodoIds = Set<String>()
        for list in out.todosWeek.values {
            for item in list { globalTodoIds.insert(item.id) }
        }
        for item in out.todosLong { globalTodoIds.insert(item.id) }
        for day in out.todosDay.values {
            for item in day.items { globalTodoIds.insert(item.id) }
        }

        func appendTodo(
            _ item: PlannerData.TaskItem,
            bucketTag: String,
            to list: inout [PlannerData.TaskItem],
            bucketIds: inout Set<String>
        ) -> Bool {
            if bucketIds.contains(item.id) { return false }
            var candidate = item
            if globalTodoIds.contains(candidate.id) {
                // Deterministic re-key keeps repeated imports of the same backup idempotent.
                let prefix = "m:\(bucketTag):"
                let maxSuffix = max(1, 200 - prefix.count)
                let derived = prefix + String(item.id.prefix(maxSuffix))
                if bucketIds.contains(derived) { return false }
                if !globalTodoIds.contains(derived) {
                    candidate.id = derived
                } else {
                    var fresh = UUID().uuidString
                    while globalTodoIds.contains(fresh) {
                        fresh = UUID().uuidString
                    }
                    candidate.id = fresh
                }
            }
            globalTodoIds.insert(candidate.id)
            bucketIds.insert(candidate.id)
            list.append(candidate)
            return true
        }

        // 4. Keep the v1 buckets, including historical items, and carry over
        // cross-week drag order using the IDs actually assigned by the merge.
        let localTodos = Dictionary(uniqueKeysWithValues: (out.todosWeek.values.flatMap { $0 } + out.todosLong).map { ($0.id, $0.text) })
        var addedIDs: [String: String] = [:]
        for weekKey in cleanIncoming.todosWeek.keys.sorted() {
            let incomingList = cleanIncoming.todosWeek[weekKey] ?? []
            guard !incomingList.isEmpty else { continue }
            var localList = out.todosWeek[weekKey] ?? []
            var bucketIds = Set(localList.map(\.id))
            for item in incomingList {
                if localTodos[item.id] == item.text { continue }
                if appendTodo(item, bucketTag: "w:\(weekKey)", to: &localList, bucketIds: &bucketIds) {
                    addedIDs[item.id] = localList.last?.id
                    summary.addedWeekTodos += 1
                }
            }
            if !localList.isEmpty {
                out.todosWeek[weekKey] = localList
            }
        }

        out.prepareRecentTodos(at: now, calendar: calendar)
        out.recentOrder?.append(contentsOf: (cleanIncoming.recentOrder ?? []).compactMap { addedIDs[$0] })

        // 5. Long-term todos
        var longIds = Set(out.todosLong.map(\.id))
        for item in cleanIncoming.todosLong {
            if localTodos[item.id] == item.text { continue }
            if appendTodo(item, bucketTag: "l", to: &out.todosLong, bucketIds: &longIds) {
                summary.addedLongTodos += 1
            }
        }

        // 6. Daily habits (todosDay)
        for dayKey in cleanIncoming.todosDay.keys.sorted() {
            guard let incomingDay = cleanIncoming.todosDay[dayKey] else { continue }
            if var localDay = out.todosDay[dayKey] {
                var issuedSet = Set(localDay.issued)
                let sharedIssued = !issuedSet.isDisjoint(with: incomingDay.issued)
                for ruleId in incomingDay.issued where !issuedSet.contains(ruleId) {
                    issuedSet.insert(ruleId)
                    localDay.issued.append(ruleId)
                }

                var bucketIds = Set(localDay.items.map(\.id))
                for item in incomingDay.items {
                    if bucketIds.contains(item.id) { continue }
                    // Same habit issued independently on two devices generates distinct UUIDs with identical text.
                    if sharedIssued,
                       let sameTextIdx = localDay.items.firstIndex(where: { $0.text == item.text }) {
                        if item.done && !localDay.items[sameTextIdx].done {
                            localDay.items[sameTextIdx].done = true
                        }
                        continue
                    }
                    if appendTodo(item, bucketTag: "d:\(dayKey)", to: &localDay.items, bucketIds: &bucketIds) {
                        summary.addedDayHabits += 1
                    }
                }
                out.todosDay[dayKey] = localDay
            } else {
                var created = PlannerData.DayTodos(items: [], issued: incomingDay.issued)
                var bucketIds = Set<String>()
                for item in incomingDay.items {
                    if appendTodo(item, bucketTag: "d:\(dayKey)", to: &created.items, bucketIds: &bucketIds) {
                        summary.addedDayHabits += 1
                    }
                }
                out.todosDay[dayKey] = created
            }
        }

        // 7. Recurring habit rules
        var ruleIds = Set(out.recurringTodos.map(\.id))
        for rule in cleanIncoming.recurringTodos where !ruleIds.contains(rule.id) {
            ruleIds.insert(rule.id)
            out.recurringTodos.append(rule)
            summary.addedRecurringRules += 1
        }

        // Materialize any newly merged recurring habits due today.
        _ = PlannerRecurrence.issueDueHabits(into: &out, on: now, calendar: calendar)

        let validated = try out.validated(calendar: calendar)
        return (validated, summary)
    }

    static func mergeHealth(
        local: HealthData,
        incoming: HealthData,
        incomingPhotos: [String: Data],
        existingPhotoFilenames: Set<String>
    ) throws -> (data: HealthData, summary: HealthMergeSummary, photosToWrite: [String: Data]) {
        let cleanLocal = try local.validated()
        let cleanIncoming = try incoming.validated()
        var summary = HealthMergeSummary()

        // 1. Settings: preserve local unless local is completely blank/default.
        let localIsBlank = cleanLocal.weights.isEmpty
            && cleanLocal.meals.isEmpty
            && cleanLocal.cachedSteps.isEmpty
            && cleanLocal.settings == .default
        let mergedSettings: HealthSettings
        if localIsBlank && cleanIncoming.settings != .default {
            mergedSettings = cleanIncoming.settings
            summary.adoptedSettings = true
        } else {
            mergedSettings = cleanLocal.settings
        }

        // 2. Weights: merge by dateKey, newer updatedAt wins.
        var weightMap: [String: WeightEntry] = [:]
        for entry in cleanLocal.weights {
            weightMap[entry.dateKey] = entry
        }
        for entry in cleanIncoming.weights {
            if let existing = weightMap[entry.dateKey] {
                if entry.updatedAt > existing.updatedAt {
                    weightMap[entry.dateKey] = entry
                    summary.updatedWeights += 1
                }
            } else {
                weightMap[entry.dateKey] = entry
                summary.addedWeights += 1
            }
        }
        let mergedWeights = weightMap.values.sorted { $0.dateKey < $1.dateKey }

        // 3. Meals: merge by id (local wins; backfill missing photo filename if available).
        var mealMap: [String: MealEntry] = [:]
        for meal in cleanLocal.meals {
            mealMap[meal.id] = meal
        }
        for incomingMeal in cleanIncoming.meals {
            if var existing = mealMap[incomingMeal.id] {
                if existing.photoFilename == nil,
                   let incomingPhoto = incomingMeal.photoFilename,
                   let safeName = sanitizedPhotoFilename(incomingPhoto),
                   incomingPhotos[safeName] != nil {
                    existing.photoFilename = safeName
                    mealMap[incomingMeal.id] = existing
                }
            } else {
                var cleanMeal = incomingMeal
                if cleanMeal.status == .analyzing {
                    cleanMeal.status = .failed
                    cleanMeal.errorMessage = "导入的记录未完成识别，点此重试。"
                }
                if let rawPhoto = cleanMeal.photoFilename {
                    cleanMeal.photoFilename = sanitizedPhotoFilename(rawPhoto)
                }
                mealMap[cleanMeal.id] = cleanMeal
                summary.addedMeals += 1
            }
        }
        let mergedMeals = mealMap.values.sorted { $0.createdAt > $1.createdAt }

        // 4. Cached steps: keep the higher step count for each day.
        var mergedSteps = cleanLocal.cachedSteps
        for (dayKey, steps) in cleanIncoming.cachedSteps {
            if let existing = mergedSteps[dayKey] {
                if steps > existing {
                    mergedSteps[dayKey] = steps
                    summary.updatedStepsDays += 1
                }
            } else {
                mergedSteps[dayKey] = steps
                summary.updatedStepsDays += 1
            }
        }

        // 5. Photos to restore: only photos referenced by merged meals and missing locally.
        var photosToWrite: [String: Data] = [:]
        for meal in mergedMeals {
            guard let rawPhoto = meal.photoFilename,
                  let safeName = sanitizedPhotoFilename(rawPhoto),
                  !existingPhotoFilenames.contains(safeName),
                  photosToWrite[safeName] == nil,
                  let photoData = incomingPhotos[safeName],
                  !photoData.isEmpty else {
                continue
            }
            photosToWrite[safeName] = photoData
            summary.restoredPhotos += 1
        }

        let merged = try HealthData(
            version: 1,
            settings: mergedSettings,
            weights: mergedWeights,
            meals: mergedMeals,
            cachedSteps: mergedSteps
        ).validated()

        return (merged, summary, photosToWrite)
    }

    static func sanitizedPhotoFilename(_ raw: String) -> String? {
        let base = URL(fileURLWithPath: raw).lastPathComponent
        guard !base.isEmpty,
              base == raw || !raw.contains(".."),
              !base.hasPrefix("."),
              !base.contains("/"),
              !base.contains("\\") else {
            return nil
        }
        let ext = (base as NSString).pathExtension.lowercased()
        guard allowedPhotoExtensions.contains(ext) else { return nil }
        return base
    }
}
