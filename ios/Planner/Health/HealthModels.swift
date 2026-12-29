import Foundation

enum HealthDate {
    static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .autoupdatingCurrent
        return cal
    }()

    static func dayKey(from date: Date, calendar: Calendar = Self.calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    static func date(fromDayKey key: String, calendar: Calendar = Self.calendar) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), year >= 1000, year <= 9999,
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), (1...31).contains(day) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = calendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = calendar.date(from: comps), dayKey(from: date, calendar: calendar) == key else {
            return nil
        }
        return date
    }

    static func startOfDay(forDayKey key: String, calendar: Calendar = Self.calendar) -> Date? {
        guard let noon = date(fromDayKey: key, calendar: calendar) else { return nil }
        return calendar.startOfDay(for: noon)
    }

    static func addDays(_ offset: Int, toDayKey key: String, calendar: Calendar = Self.calendar) -> String? {
        guard let base = date(fromDayKey: key, calendar: calendar),
              let next = calendar.date(byAdding: .day, value: offset, to: base) else {
            return nil
        }
        return dayKey(from: next, calendar: calendar)
    }

    static func shortLabel(forDayKey key: String, todayKey: String, calendar: Calendar = Self.calendar) -> String {
        if key == todayKey { return "今天" }
        if let yesterday = addDays(-1, toDayKey: todayKey, calendar: calendar), key == yesterday {
            return "昨天"
        }
        guard let date = date(fromDayKey: key, calendar: calendar) else { return key }
        let comps = calendar.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 0)月\(comps.day ?? 0)日"
    }

    static func headerLabel(for date: Date, calendar: Calendar = Self.calendar) -> String {
        let comps = calendar.dateComponents([.month, .day, .weekday], from: date)
        let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
        let wd = weekdays[max(0, min(6, (comps.weekday ?? 1) - 1))]
        return "\(comps.month ?? 0)月\(comps.day ?? 0)日 · 周\(wd)"
    }

    static func shortAxisLabel(forDayKey key: String, calendar: Calendar = Self.calendar) -> String {
        guard let date = date(fromDayKey: key, calendar: calendar) else { return key }
        let comps = calendar.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 0)/\(comps.day ?? 0)"
    }
}

struct WeightEntry: Codable, Equatable, Identifiable {
    var id: String { dateKey }
    let dateKey: String
    var weightKg: Double
    var updatedAt: Date

    init(dateKey: String, weightKg: Double, updatedAt: Date = Date()) {
        self.dateKey = dateKey
        self.weightKg = (weightKg * 10).rounded() / 10
        self.updatedAt = updatedAt
    }
}

struct MealFoodItem: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var calories: Int

    init(id: String = UUID().uuidString, name: String, calories: Int) {
        self.id = id
        self.name = name
        self.calories = max(0, calories)
    }
}

enum MealAnalysisStatus: String, Codable, Equatable {
    case analyzing
    case ready
    case failed
}

struct MealEntry: Codable, Equatable, Identifiable {
    var slot: String?
    let id: String
    let dateKey: String
    let createdAt: Date
    var photoFilename: String?
    var userDescription: String
    var title: String
    var calories: Int
    var proteinG: Int?
    var carbsG: Int?
    var fatG: Int?
    var items: [MealFoodItem]
    var aiNote: String
    var aiModelID: String?
    var status: MealAnalysisStatus
    var errorMessage: String?

    init(
        id: String = UUID().uuidString,
        dateKey: String,
        createdAt: Date = Date(),
        photoFilename: String? = nil,
        userDescription: String = "",
        title: String = "识别中…",
        calories: Int = 0,
        proteinG: Int? = nil,
        carbsG: Int? = nil,
        fatG: Int? = nil,
        items: [MealFoodItem] = [],
        aiNote: String = "",
        status: MealAnalysisStatus = .ready,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.dateKey = dateKey
        self.createdAt = createdAt
        self.photoFilename = photoFilename
        self.userDescription = userDescription
        self.title = title
        self.calories = max(0, calories)
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.items = items
        self.aiNote = aiNote
        self.status = status
        self.errorMessage = errorMessage
    }
}

enum ThinkingEffort: String, Codable, Equatable, CaseIterable, Identifiable {
    case auto = "auto"
    case none = "none"
    case minimal = "minimal"
    case low = "low"
    case medium = "medium"
    case high = "high"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "默认"
        case .none: return "关闭"
        case .minimal: return "极低"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        }
    }

    var reasoningPayload: [String: Any]? {
        switch self {
        case .auto: return nil
        default: return ["effort": rawValue]
        }
    }
}

struct OpenRouterModel: Identifiable, Equatable, Codable {
    let id: String
    let name: String
    let supportsImageInput: Bool
    let supportsReasoning: Bool
    let contextLength: Int?
}

struct AIConfig: Codable, Equatable {
    static let openRouterChatURL = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
    static let openRouterModelsURL = URL(string: "https://openrouter.ai/api/v1/models")!
    static let defaultModel = "openai/gpt-4o-mini"
    static let photoAlternatives: [(id: String, name: String)] = [
        ("openai/gpt-6.2-sol", "GPT-6.2 Sol"),
        ("qwen/qwen4-max", "Qwen4 Max"),
    ]

    var model: String
    var thinkingEffort: ThinkingEffort
    var photoFallbackEnabled: Bool

    var photoFallbacks: [(id: String, name: String)] {
        guard photoFallbackEnabled else { return [] }
        let primary = Self.normalizeModelID(model).lowercased().prefix { $0 != ":" }
        return Self.photoAlternatives.filter { $0.id != primary }
    }

    static let `default` = AIConfig(
        model: defaultModel,
        thinkingEffort: .auto
    )

    init(model: String = defaultModel, thinkingEffort: ThinkingEffort = .auto, photoFallbackEnabled: Bool = true) {
        self.model = Self.normalizeModelID(model)
        self.thinkingEffort = thinkingEffort
        self.photoFallbackEnabled = photoFallbackEnabled
    }

    enum CodingKeys: String, CodingKey {
        case model
        case thinkingEffort
        case photoFallbackEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawModel = (try? container.decodeIfPresent(String.self, forKey: .model)) ?? Self.defaultModel
        self.model = Self.normalizeModelID(rawModel)
        self.thinkingEffort = (try? container.decodeIfPresent(ThinkingEffort.self, forKey: .thinkingEffort)) ?? .auto
        self.photoFallbackEnabled = try container.decodeIfPresent(Bool.self, forKey: .photoFallbackEnabled) ?? true
    }

    static func normalizeModelID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultModel }
        switch trimmed {
        case "gpt-4o-mini": return "openai/gpt-4o-mini"
        case "gpt-4o": return "openai/gpt-4o"
        case "qwen-vl-max": return "qwen/qwen2.5-vl-72b-instruct"
        default: return trimmed
        }
    }
}

struct HealthSettings: Codable, Equatable {
    var dailyCalorieLimit: Int
    var ai: AIConfig

    static let `default` = HealthSettings(
        dailyCalorieLimit: 1800,
        ai: .default
    )
}

struct HealthData: Codable, Equatable {
    var version: Int
    var settings: HealthSettings
    var weights: [WeightEntry]
    var meals: [MealEntry]
    /// Cached step counts per day so historical calorie charts remain accurate even before HealthKit responds.
    var cachedSteps: [String: Int]

    init(
        version: Int = 1,
        settings: HealthSettings = .default,
        weights: [WeightEntry] = [],
        meals: [MealEntry] = [],
        cachedSteps: [String: Int] = [:]
    ) {
        self.version = version
        self.settings = settings
        self.weights = weights
        self.meals = meals
        self.cachedSteps = cachedSteps
    }

    static let empty = HealthData()

    func validated() throws -> HealthData {
        var result = self
        result.version = 1
        result.settings.dailyCalorieLimit = max(500, min(10000, result.settings.dailyCalorieLimit))
        result.settings.ai.model = AIConfig.normalizeModelID(result.settings.ai.model)

        var weightMap: [String: WeightEntry] = [:]
        for entry in result.weights {
            guard HealthDate.date(fromDayKey: entry.dateKey) != nil,
                  entry.weightKg.isFinite, entry.weightKg >= 20, entry.weightKg <= 400 else {
                throw HealthError.invalidData
            }
            if let existing = weightMap[entry.dateKey], existing.updatedAt > entry.updatedAt {
                continue
            }
            weightMap[entry.dateKey] = WeightEntry(
                dateKey: entry.dateKey,
                weightKg: entry.weightKg,
                updatedAt: entry.updatedAt
            )
        }
        result.weights = weightMap.values.sorted { $0.dateKey < $1.dateKey }

        var mealIds = Set<String>()
        result.meals = try result.meals.map { meal in
            guard !meal.id.isEmpty, !mealIds.contains(meal.id),
                  HealthDate.date(fromDayKey: meal.dateKey) != nil else {
                throw HealthError.invalidData
            }
            mealIds.insert(meal.id)
            var clean = meal
            clean.calories = max(0, min(20000, meal.calories))
            return clean
        }.sorted { $0.createdAt > $1.createdAt }

        var cleanSteps: [String: Int] = [:]
        for (day, steps) in result.cachedSteps {
            if HealthDate.date(fromDayKey: day) != nil && steps >= 0 {
                cleanSteps[day] = min(steps, 200_000)
            }
        }
        result.cachedSteps = cleanSteps
        return result
    }
}

enum HealthError: LocalizedError, Equatable {
    case invalidData
    case missingAPIKey
    case invalidEndpoint
    case aiRequestFailed(String)
    case aiParseFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidData:
            return "健康数据格式不正确，未覆盖原记录。"
        case .missingAPIKey:
            return "请先在右上角「设置」中填写 OpenRouter API Key。"
        case .invalidEndpoint:
            return "AI 接口地址格式不正确，请检查设置中的 Base URL。"
        case .aiRequestFailed(let message):
            return message
        case .aiParseFailed(let message):
            return "未能解析 AI 返回的热量结果：\(message)"
        }
    }
}

enum WeightTimeRange: String, CaseIterable, Identifiable {
    case days7 = "7天"
    case days30 = "30天"
    case days90 = "90天"
    case all = "全部"

    var id: String { rawValue }

    var dayCount: Int? {
        switch self {
        case .days7: return 7
        case .days30: return 30
        case .days90: return 90
        case .all: return nil
        }
    }
}

struct DayCalorieSummary: Equatable {
    let dateKey: String
    let dailyLimit: Int
    let steps: Int
    let stepCalories: Int
    let intakeCalories: Int
    let mealCount: Int
    let analyzingCount: Int

    var totalBudget: Int { dailyLimit + stepCalories }
    var remaining: Int { totalBudget - intakeCalories }
    var isOverBudget: Bool { remaining < 0 }
    var progress: Double {
        guard totalBudget > 0 else { return 0 }
        return min(1.0, max(0.0, Double(intakeCalories) / Double(totalBudget)))
    }
}

struct WeightStats: Equatable {
    let entries: [WeightEntry]
    let latest: WeightEntry?
    let deltaKg: Double?
    let averageKg: Double?
    let minKg: Double?
    let maxKg: Double?
}

struct DailyCaloriePoint: Equatable, Identifiable {
    var id: String { dateKey }
    let dateKey: String
    let label: String
    let intake: Int
    let budget: Int
    let steps: Int
    var withinBudget: Bool { intake <= budget }
}

struct AIMealAnalysis: Equatable {
    let title: String
    let calories: Int
    let proteinG: Int?
    let carbsG: Int?
    let fatG: Int?
    let items: [MealFoodItem]
    let note: String
}

struct OpenRouterError: LocalizedError {
    let code: Int
    let message: String
    let type: String
    let isRegional: Bool

    init(status: Int, error: [String: Any]?, message: String = "") {
        let metadata = error?["metadata"] as? [String: Any]
        let embeddedCode = error?["code"] as? Int ?? (error?["code"] as? String).flatMap(Int.init)
        code = (200...299).contains(status) ? (embeddedCode ?? 0) : status
        self.message = error?["message"] as? String ?? message
        type = metadata?["error_type"] as? String ?? ""
        let details = [self.message, type, metadata?["provider_code"] as? String, metadata?["raw"] as? String]
            .compactMap { $0 }.joined(separator: " ").lowercased()
        isRegional = ["region", "country", "location", "territory", "geographic", "地区", "区域", "国家"]
            .contains { details.contains($0) }
    }

    var errorDescription: String? {
        switch code {
        case 401: return "OpenRouter API Key 无效（401），请检查饮食识别设置。"
        case 402: return "OpenRouter 余额不足（402）。"
        case 403 where isRegional: return "当前地区无法使用此模型。"
        case 403: return "OpenRouter 拒绝请求（403），请检查权限或内容限制。"
        case 404: return "所选模型不可用（404），请重新选择模型。"
        case 429: return "请求过于频繁（429），请稍后重试。"
        case 0: return "AI 接口返回错误：\(message)"
        default: return "OpenRouter 返回错误（\(code)）\(message.isEmpty ? "" : "：\(message)")"
        }
    }
}

enum HealthAnalytics {
    static let defaultReferenceWeightKg: Double = 65.0

    /// Estimates calories burned from step count, scaled by the user's latest recorded weight (kg).
    /// Approximate physiological factor: 0.0005 * weightKg kcal/step (~35 kcal per 1,000 steps at 70 kg).
    static func caloriesBurned(steps: Int, weightKg: Double?) -> Int {
        guard steps > 0 else { return 0 }
        let weight = (weightKg ?? defaultReferenceWeightKg)
        let clampedWeight = min(max(weight, 35.0), 200.0)
        return Int((Double(steps) * 0.0005 * clampedWeight).rounded())
    }

    static func latestWeight(in data: HealthData, onOrBefore dateKey: String? = nil) -> WeightEntry? {
        if let dateKey {
            return data.weights
                .filter { $0.dateKey <= dateKey }
                .max(by: { $0.dateKey < $1.dateKey })
                ?? data.weights.max(by: { $0.dateKey < $1.dateKey })
        }
        return data.weights.max(by: { $0.dateKey < $1.dateKey })
    }

    static func daySummary(for dateKey: String, data: HealthData, steps: Int) -> DayCalorieSummary {
        let dayMeals = data.meals.filter { $0.dateKey == dateKey }
        let intake = dayMeals.reduce(0) { $0 + ($1.status == .ready ? $1.calories : 0) }
        let analyzing = dayMeals.filter { $0.status == .analyzing }.count
        let refWeight = latestWeight(in: data, onOrBefore: dateKey)?.weightKg
        let stepKcal = caloriesBurned(steps: max(0, steps), weightKg: refWeight)
        return DayCalorieSummary(
            dateKey: dateKey,
            dailyLimit: data.settings.dailyCalorieLimit,
            steps: max(0, steps),
            stepCalories: stepKcal,
            intakeCalories: intake,
            mealCount: dayMeals.count,
            analyzingCount: analyzing
        )
    }

    static func weightStats(
        entries: [WeightEntry],
        range: WeightTimeRange,
        referenceDate: Date = Date(),
        calendar: Calendar = HealthDate.calendar
    ) -> WeightStats {
        let sorted = entries.sorted { $0.dateKey < $1.dateKey }
        let filtered: [WeightEntry]
        if let days = range.dayCount {
            let todayKey = HealthDate.dayKey(from: referenceDate, calendar: calendar)
            let cutoffKey = HealthDate.addDays(-(days - 1), toDayKey: todayKey, calendar: calendar) ?? todayKey
            filtered = sorted.filter { $0.dateKey >= cutoffKey && $0.dateKey <= todayKey }
        } else {
            filtered = sorted
        }
        guard !filtered.isEmpty else {
            return WeightStats(entries: [], latest: sorted.last, deltaKg: nil, averageKg: nil, minKg: nil, maxKg: nil)
        }
        let values = filtered.map(\.weightKg)
        let avg = values.reduce(0, +) / Double(values.count)
        let delta: Double? = filtered.count >= 2
            ? ((filtered.last!.weightKg - filtered.first!.weightKg) * 10).rounded() / 10
            : nil
        return WeightStats(
            entries: filtered,
            latest: filtered.last,
            deltaKg: delta,
            averageKg: (avg * 10).rounded() / 10,
            minKg: values.min(),
            maxKg: values.max()
        )
    }

    static func recentCalorieSeries(
        days: Int = 7,
        referenceDate: Date = Date(),
        data: HealthData,
        stepsByDay: [String: Int],
        calendar: Calendar = HealthDate.calendar
    ) -> [DailyCaloriePoint] {
        let count = max(1, days)
        let todayKey = HealthDate.dayKey(from: referenceDate, calendar: calendar)
        return (0..<count).reversed().compactMap { offset -> DailyCaloriePoint? in
            guard let key = HealthDate.addDays(-offset, toDayKey: todayKey, calendar: calendar) else { return nil }
            let steps = stepsByDay[key] ?? data.cachedSteps[key] ?? 0
            let summary = daySummary(for: key, data: data, steps: steps)
            return DailyCaloriePoint(
                dateKey: key,
                label: HealthDate.shortAxisLabel(forDayKey: key, calendar: calendar),
                intake: summary.intakeCalories,
                budget: summary.totalBudget,
                steps: steps
            )
        }
    }

    static func chatCompletionsURL(from baseURL: String) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw HealthError.invalidEndpoint }
        let normalized = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        let target: String
        if normalized.lowercased().hasSuffix("/chat/completions") {
            target = normalized
        } else {
            target = normalized + "/chat/completions"
        }
        guard let url = URL(string: target),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil else {
            throw HealthError.invalidEndpoint
        }
        return url
    }

    static func parseOpenRouterModels(_ data: Data) throws -> [OpenRouterModel] {
        struct RawArchitecture: Decodable {
            let modality: String?
            let input_modalities: [String]?
        }
        struct RawModel: Decodable {
            let id: String?
            let name: String?
            let context_length: Int?
            let architecture: RawArchitecture?
            let supported_parameters: [String]?
        }
        struct Response: Decodable {
            let data: [RawModel]?
        }
        let decoded: Response
        do {
            decoded = try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw HealthError.aiRequestFailed("未能解析 OpenRouter 模型列表。")
        }
        var seen = Set<String>()
        return (decoded.data ?? []).compactMap { item -> OpenRouterModel? in
            let id = (item.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !seen.contains(id) else { return nil }
            seen.insert(id)
            let name = (item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let inputModalities = (item.architecture?.input_modalities ?? []).map { $0.lowercased() }
            let modality = (item.architecture?.modality ?? "").lowercased()
            let supportsImage = inputModalities.contains("image") || modality.contains("image")
            let params = Set((item.supported_parameters ?? []).map { $0.lowercased() })
            let supportsReasoning = params.contains("reasoning") || params.contains("include_reasoning")
            return OpenRouterModel(
                id: id,
                name: name.isEmpty ? id : name,
                supportsImageInput: supportsImage,
                supportsReasoning: supportsReasoning,
                contextLength: item.context_length
            )
        }
    }

    static func parseChatCompletionEnvelope(_ data: Data, status: Int = 200, requireFinalAnswer: Bool = false) throws -> String {
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let first = (object?["choices"] as? [[String: Any]])?.first
        // OpenRouter can report a provider failure alongside partial content even on HTTP 200.
        let error = object?["error"] as? [String: Any] ?? first?["error"] as? [String: Any]
        let message = (object?["message"] ?? object?["msg"]) as? String ?? ""
        if !(200...299).contains(status) || error != nil || (first == nil && !message.isEmpty) {
            throw OpenRouterError(status: status, error: error, message: message)
        }
        guard !data.isEmpty else {
            throw HealthError.aiRequestFailed("AI 接口返回内容为空，请检查 Base URL 和网络。")
        }

        let rawPreview = String(data: data.prefix(240), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if rawPreview.hasPrefix("<") {
            throw HealthError.aiRequestFailed("接口返回了网页而非 JSON，请检查 Base URL 是否完整（通常需以 /v1 结尾）。")
        }

        guard let root = object else {
            let snippet = String(rawPreview.prefix(100))
            throw HealthError.aiRequestFailed("接口返回的不是合法 JSON：\(snippet)")
        }

        if let first {
            let finish = first["finish_reason"] as? String
            if finish == "content_filter" {
                throw OpenRouterError(status: 403, error: nil)
            }
            if requireFinalAnswer && (finish == "length" || finish == "error") {
                throw HealthError.aiRequestFailed("模型未完整返回识别结果。")
            }
            if let message = first["message"] as? [String: Any] {
                if let refusal = message["refusal"] as? String, !refusal.isEmpty {
                    throw OpenRouterError(status: 403, error: nil)
                }
                let contentText = extractTextField(message["content"])
                if !contentText.isEmpty { return contentText }
                if !requireFinalAnswer {
                    let reasoningText = extractTextField(message["reasoning_content"] ?? message["reasoning"])
                    if !reasoningText.isEmpty { return reasoningText }
                }
            }
            if let legacyText = first["text"] as? String {
                let trimmed = legacyText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if let finish, !finish.isEmpty {
                throw HealthError.aiRequestFailed("模型未输出文本（finish_reason: \(finish)），请重试或更换模型。")
            }
        }

        if let outputText = root["output_text"] as? String {
            let trimmed = outputText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }

        let snippet = String(rawPreview.prefix(120))
        throw HealthError.aiRequestFailed("接口响应不符合 OpenAI Chat Completions 格式：\(snippet)")
    }

    private static func extractTextField(_ value: Any?) -> String {
        if let str = value as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let parts = value as? [[String: Any]] {
            let joined = parts.compactMap { part -> String? in
                if let text = part["text"] as? String { return text }
                if let content = part["content"] as? String { return content }
                return nil
            }.joined(separator: "\n")
            return joined.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    static func parseAIResponse(_ rawContent: String, requirePhotoDetails: Bool = false) throws -> AIMealAnalysis {
        let cleaned = extractJSONObject(from: rawContent)
        guard let data = cleaned.data(using: .utf8) else {
            throw HealthError.aiParseFailed("返回文本为空")
        }
        struct RawItem: Decodable {
            let name: String?
            let calories: Double?
        }
        struct RawPayload: Decodable {
            let title: String?
            let calories: Double?
            let protein_g: Double?
            let carbs_g: Double?
            let fat_g: Double?
            let items: [RawItem]?
            let note: String?
        }
        let decoded: RawPayload
        do {
            decoded = try JSONDecoder().decode(RawPayload.self, from: data)
        } catch {
            throw HealthError.aiParseFailed("格式非合法 JSON")
        }
        let title = (decoded.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let note = (decoded.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let items = decoded.items ?? []
        if requirePhotoDetails {
            let macros = [decoded.protein_g, decoded.carbs_g, decoded.fat_g].compactMap { $0 }
            guard !title.isEmpty, !note.isEmpty, (1...5).contains(items.count),
                  let total = decoded.calories, (0...15000).contains(total),
                  macros.count == 3, macros.allSatisfy({ (0...5000).contains($0) }),
                  total > 0 || macros.allSatisfy({ $0 == 0 }) else {
                throw HealthError.aiParseFailed("未能可靠估算这张照片，请补充食物和份量。")
            }
        }
        func rounded(_ value: Double) throws -> Int {
            guard let result = Int(exactly: value.rounded()) else {
                throw HealthError.aiParseFailed("数值超出合理范围")
            }
            return result
        }
        let parsedItems: [MealFoodItem] = try items.compactMap { item in
            let name = (item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if requirePhotoDetails {
                guard !name.isEmpty, let kcal = item.calories, (0...10000).contains(kcal) else {
                    throw HealthError.aiParseFailed("食物明细不完整")
                }
            }
            guard !name.isEmpty else { return nil }
            let kcal = try max(0, min(10000, rounded(item.calories ?? 0)))
            return MealFoodItem(name: name, calories: kcal)
        }
        let sumItems = parsedItems.reduce(0) { $0 + $1.calories }
        let rawTotal = try decoded.calories.map(rounded) ?? sumItems
        guard rawTotal >= 0, rawTotal <= 15000 else {
            throw HealthError.aiParseFailed("热量数值超出合理范围")
        }
        if requirePhotoDetails && rawTotal != sumItems {
            throw HealthError.aiParseFailed("食物明细与总热量不一致")
        }
        let finalTitle = title.isEmpty ? (parsedItems.first?.name ?? "餐食记录") : title
        return AIMealAnalysis(
            title: finalTitle,
            calories: rawTotal,
            proteinG: try decoded.protein_g.map { max(0, try rounded($0)) },
            carbsG: try decoded.carbs_g.map { max(0, try rounded($0)) },
            fatG: try decoded.fat_g.map { max(0, try rounded($0)) },
            items: parsedItems,
            note: note
        )
    }

    private static func extractJSONObject(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = trimmed.firstIndex(of: "{"), let end = trimmed.lastIndex(of: "}"), start <= end {
            return String(trimmed[start...end])
        }
        return trimmed
    }
}
