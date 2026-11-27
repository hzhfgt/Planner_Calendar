// Run on macOS with HealthModels.swift and HealthStorage.swift. Writes use a temporary directory.
import Foundation

private func expect(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

@main
private enum HealthDataTests {
    static func main() async throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!

        // 1. Date helpers
        let refDate = HealthDate.date(fromDayKey: "2026-11-27", calendar: cal)!
        expect(HealthDate.dayKey(from: refDate, calendar: cal) == "2026-11-27", "dayKey round-trip")
        expect(HealthDate.addDays(-6, toDayKey: "2026-11-27", calendar: cal) == "2026-11-21", "addDays -6")
        expect(HealthDate.date(fromDayKey: "2026-02-29", calendar: cal) == nil, "reject invalid calendar date")

        // 2. Step calories & daily remaining math
        expect(HealthAnalytics.caloriesBurned(steps: 10_000, weightKg: 70.0) == 350, "10k steps at 70kg = 350 kcal")
        expect(HealthAnalytics.caloriesBurned(steps: 10_000, weightKg: nil) == 325, "10k steps fallback 65kg = 325 kcal")
        expect(HealthAnalytics.caloriesBurned(steps: 0, weightKg: 70.0) == 0, "0 steps = 0 kcal")

        let data = try HealthData(
            settings: HealthSettings(dailyCalorieLimit: 1800, ai: .default),
            weights: [
                WeightEntry(dateKey: "2026-11-21", weightKg: 71.2, updatedAt: Date(timeIntervalSince1970: 100)),
                WeightEntry(dateKey: "2026-11-24", weightKg: 70.6, updatedAt: Date(timeIntervalSince1970: 200)),
                WeightEntry(dateKey: "2026-11-27", weightKg: 70.0, updatedAt: Date(timeIntervalSince1970: 300)),
                // Duplicate date with newer timestamp should win after validation
                WeightEntry(dateKey: "2026-11-27", weightKg: 69.8, updatedAt: Date(timeIntervalSince1970: 400)),
            ],
            meals: [
                MealEntry(id: "m1", dateKey: "2026-11-27", title: "早餐燕麦", calories: 420, status: .ready),
                MealEntry(id: "m2", dateKey: "2026-11-27", title: "鸡胸肉饭", calories: 680, status: .ready),
                MealEntry(id: "m3", dateKey: "2026-11-27", title: "识别中", calories: 999, status: .analyzing),
                MealEntry(id: "m4", dateKey: "2026-11-26", title: "火锅", calories: 2100, status: .ready),
            ],
            cachedSteps: ["2026-11-26": 4000, "2026-11-27": 8000]
        ).validated()

        expect(data.weights.count == 3, "duplicate weight day deduplicated")
        expect(data.weights.last?.weightKg == 69.8, "latest weight entry kept for same day")

        let todaySummary = HealthAnalytics.daySummary(for: "2026-11-27", data: data, steps: 8000)
        // 8000 * 0.0005 * 69.8 = 279.2 -> 279 kcal
        expect(todaySummary.stepCalories == 279, "step calories use latest weight")
        expect(todaySummary.intakeCalories == 1100, "analyzing meal excluded from intake")
        expect(todaySummary.analyzingCount == 1, "analyzing meal counted")
        expect(todaySummary.totalBudget == 2079, "budget = limit + step calories")
        expect(todaySummary.remaining == 979, "remaining = 2079 - 1100")
        expect(!todaySummary.isOverBudget, "within budget")

        let yesterdaySummary = HealthAnalytics.daySummary(for: "2026-11-26", data: data, steps: 4000)
        // 4000 * 0.0005 * 70.6 (latest on or before 11-26) = 141.2 -> 141
        expect(yesterdaySummary.stepCalories == 141, "historical day uses weight on or before that day")
        expect(yesterdaySummary.remaining == -159, "over budget negative remaining")
        expect(yesterdaySummary.isOverBudget, "over budget flag")

        // 3. Weight stats
        let stats7 = HealthAnalytics.weightStats(entries: data.weights, range: .days7, referenceDate: refDate, calendar: cal)
        expect(stats7.entries.count == 3, "3 entries in 7-day range")
        expect(stats7.deltaKg == -1.4, "delta = 69.8 - 71.2 = -1.4")
        expect(stats7.minKg == 69.8 && stats7.maxKg == 71.2, "min and max kg")

        // 4. Recent 7-day calorie series
        let series = HealthAnalytics.recentCalorieSeries(
            days: 7,
            referenceDate: refDate,
            data: data,
            stepsByDay: ["2026-11-27": 8000],
            calendar: cal
        )
        expect(series.count == 7, "7-day series count")
        expect(series.last?.dateKey == "2026-11-27" && series.last?.intake == 1100, "series ends today")
        expect(series[5].dateKey == "2026-11-26" && !series[5].withinBudget, "series reflects over-budget day")

        // 5. OpenAI-compatible URL normalization
        expect(
            try HealthAnalytics.chatCompletionsURL(from: "https://api.openai.com/v1").absoluteString
                == "https://api.openai.com/v1/chat/completions",
            "append /chat/completions"
        )
        expect(
            try HealthAnalytics.chatCompletionsURL(from: "https://dashscope.aliyuncs.com/compatible-mode/v1/").absoluteString
                == "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions",
            "strip trailing slash before appending"
        )
        expect(
            try HealthAnalytics.chatCompletionsURL(from: "https://openrouter.ai/api/v1/chat/completions").absoluteString
                == "https://openrouter.ai/api/v1/chat/completions",
            "preserve existing /chat/completions"
        )
        do {
            _ = try HealthAnalytics.chatCompletionsURL(from: "ftp://example.com")
            expect(false, "should reject non-http scheme")
        } catch {}

        // 6. AI response parsing (raw + fenced + fallback sum)
        let fenced = """
        ```json
        {
          "title": "香煎三文鱼配糙米",
          "calories": 540,
          "protein_g": 36,
          "carbs_g": 45,
          "fat_g": 22,
          "items": [
            {"name": "三文鱼 150g", "calories": 310},
            {"name": "糙米饭 150g", "calories": 180},
            {"name": "芦笋", "calories": 50}
          ],
          "note": "优质蛋白与健康脂肪"
        }
        ```
        """
        let parsed = try HealthAnalytics.parseAIResponse(fenced)
        expect(parsed.title == "香煎三文鱼配糙米", "parsed title")
        expect(parsed.calories == 540 && parsed.proteinG == 36 && parsed.items.count == 3, "parsed macros & items")

        let noTotal = #"{"title": "拿铁与吐司", "items": [{"name": "拿铁", "calories": 150}, {"name": "全麦吐司", "calories": 210}]}"#
        let parsedSum = try HealthAnalytics.parseAIResponse(noTotal)
        expect(parsedSum.calories == 360, "fallback sum from items")

        do {
            _ = try HealthAnalytics.parseAIResponse("not json at all")
            expect(false, "should fail on invalid JSON")
        } catch {}

        // 6b. OpenAI Chat Completions envelope parsing (standard, parts, reasoning fallback, HTTP 200 error, HTML)
        let standardEnv = #"{"choices":[{"message":{"content":"OK"}}]}"#.data(using: .utf8)!
        expect(try HealthAnalytics.parseChatCompletionEnvelope(standardEnv) == "OK", "standard string content")

        let partsEnv = #"{"choices":[{"message":{"content":[{"type":"text","text":"OK"}]}}]}"#.data(using: .utf8)!
        expect(try HealthAnalytics.parseChatCompletionEnvelope(partsEnv) == "OK", "array content parts")

        let reasoningEnv = #"{"choices":[{"message":{"content":"","reasoning_content":"OK"}}]}"#.data(using: .utf8)!
        expect(try HealthAnalytics.parseChatCompletionEnvelope(reasoningEnv) == "OK", "reasoning_content fallback")

        let http200Error = #"{"error":{"message":"invalid model"}}"#.data(using: .utf8)!
        do {
            _ = try HealthAnalytics.parseChatCompletionEnvelope(http200Error)
            expect(false, "should surface HTTP 200 error payload")
        } catch {
            expect(error.localizedDescription.contains("invalid model"), "error message propagated")
        }

        let htmlResp = "<html><body>Not Found</body></html>".data(using: .utf8)!
        do {
            _ = try HealthAnalytics.parseChatCompletionEnvelope(htmlResp)
            expect(false, "should reject HTML page")
        } catch {
            expect(error.localizedDescription.contains("/v1"), "HTML response hints /v1")
        }

        // 6c. OpenRouter models parsing, ThinkingEffort payload & legacy AIConfig migration
        let modelsJSON = """
        {
          "data": [
            {
              "id": "google/gemini-2.5-flash",
              "name": "Google: Gemini 2.5 Flash",
              "context_length": 1048576,
              "architecture": {"input_modalities": ["text", "image"], "modality": "text+image->text"},
              "supported_parameters": ["reasoning", "temperature"]
            },
            {
              "id": "deepseek/deepseek-chat",
              "name": "DeepSeek Chat",
              "architecture": {"input_modalities": ["text"], "modality": "text->text"},
              "supported_parameters": ["temperature"]
            }
          ]
        }
        """.data(using: .utf8)!
        let parsedModels = try HealthAnalytics.parseOpenRouterModels(modelsJSON)
        expect(parsedModels.count == 2, "parsed 2 OpenRouter models")
        expect(parsedModels[0].supportsImageInput && parsedModels[0].supportsReasoning, "gemini supports image & reasoning")
        expect(!parsedModels[1].supportsImageInput && !parsedModels[1].supportsReasoning, "deepseek text-only")

        expect(ThinkingEffort.auto.reasoningPayload == nil, "auto effort omits reasoning field")
        expect((ThinkingEffort.medium.reasoningPayload?["effort"] as? String) == "medium", "medium effort payload")

        let legacyAI = #"{"baseURL":"https://api.openai.com/v1","model":"gpt-4o-mini"}"#.data(using: .utf8)!
        let migratedAI = try JSONDecoder().decode(AIConfig.self, from: legacyAI)
        expect(migratedAI.model == "openai/gpt-4o-mini" && migratedAI.thinkingEffort == .auto, "legacy AIConfig migrates cleanly")

        // 7. Disk persistence & photo cleanup
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("health-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let files = HealthFiles(directory: scratch)
        expect(try await files.read() == .empty, "empty read when file missing")
        try await files.write(data)
        let reloaded = try await files.read()
        expect(reloaded.weights.count == 3 && reloaded.meals.count == 4, "round-trip disk persistence")

        let photoName = try await files.savePhoto(Data([0xFF, 0xD8, 0xFF]), id: "m1")
        expect(await files.readPhotoData(filename: photoName) == Data([0xFF, 0xD8, 0xFF]), "photo saved and read")
        await files.deletePhoto(filename: photoName)
        expect(await files.readPhotoData(filename: photoName) == nil, "photo deleted")

        let exported = try await files.exportJSON(reloaded)
        let imported = try await files.decodeBackup(exported)
        expect(imported.settings.dailyCalorieLimit == 1800 && imported.weights.count == 3, "backup round-trip")

        print("HealthDataTests: all assertions passed")
    }
}
