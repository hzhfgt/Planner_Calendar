import Foundation
import UIKit

enum MealAIService {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 90
        return URLSession(configuration: config)
    }()

    static func compressPhoto(_ image: UIImage, maxDimension: CGFloat = 1024, quality: CGFloat = 0.76) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let longest = max(size.width, size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1.0
        let targetSize = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    static func fetchModels(apiKey: String? = nil) async throws -> [OpenRouterModel] {
        var request = URLRequest(url: AIConfig.openRouterModelsURL)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://shiguangplanner.local", forHTTPHeaderField: "HTTP-Referer")
        request.setValue("Shiguang Planner", forHTTPHeaderField: "X-Title")
        if let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw HealthError.aiRequestFailed("拉取 OpenRouter 模型列表失败：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw HealthError.aiRequestFailed("拉取模型列表失败（HTTP \(code)）。")
        }
        return try HealthAnalytics.parseOpenRouterModels(data)
    }

    static func analyzeMeal(
        photoData: Data?,
        description: String,
        config: AIConfig,
        apiKey: String
    ) async throws -> AIMealAnalysis {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw HealthError.missingAPIKey }

        let systemPrompt = """
        你是一名专业、克制的营养估算助手。请根据用户提供的餐食照片和/或文字描述，估算这顿饭的总热量（千卡 kcal）及主要食物构成。
        请严格只输出一个 JSON 对象，不要输出多余说明或 Markdown 标记，格式如下：
        {
          "title": "简短中文菜名（不超过14字）",
          "calories": 520,
          "protein_g": 32,
          "carbs_g": 48,
          "fat_g": 18,
          "items": [
            {"name": "食物名及估算份量", "calories": 280}
          ],
          "note": "一句话简短估算依据（不超过30字）"
        }
        要求：calories、protein_g、carbs_g、fat_g 均为非负整数；items 列出 1-5 项主要食材及各自估算热量，合计与 calories 一致。
        """

        let cleanDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let userContent: Any
        if let photoData {
            let textInstruction = cleanDescription.isEmpty
                ? "请根据这张餐食照片估算这顿饭的热量。"
                : "请结合图片和我的补充说明估算这顿饭的热量：\(cleanDescription)"
            let base64 = photoData.base64EncodedString()
            userContent = [
                ["type": "text", "text": textInstruction],
                [
                    "type": "image_url",
                    "image_url": [
                        "url": "data:image/jpeg;base64,\(base64)",
                        "detail": "auto",
                    ],
                ],
            ]
        } else {
            userContent = "请根据以下文字描述估算这顿饭的热量：\(cleanDescription)"
        }

        var body: [String: Any] = [
            "model": AIConfig.normalizeModelID(config.model),
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent],
            ],
        ]
        if let reasoning = config.thinkingEffort.reasoningPayload {
            body["reasoning"] = reasoning
        }

        let content = try await sendChatRequest(apiKey: trimmedKey, body: body)
        return try HealthAnalytics.parseAIResponse(content)
    }

    static func testConnection(config: AIConfig, apiKey: String) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw HealthError.missingAPIKey }
        let model = AIConfig.normalizeModelID(config.model)
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "user", "content": "请只回复 OK"],
            ],
        ]
        if let reasoning = config.thinkingEffort.reasoningPayload {
            body["reasoning"] = reasoning
        }
        _ = try await sendChatRequest(apiKey: trimmedKey, body: body)
        let effortSuffix = config.thinkingEffort == .auto ? "" : " · Thinking: \(config.thinkingEffort.label)"
        return "连接成功（\(model)\(effortSuffix)）"
    }

    private static func sendChatRequest(apiKey: String, body: [String: Any]) async throws -> String {
        var request = URLRequest(url: AIConfig.openRouterChatURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("https://shiguangplanner.local", forHTTPHeaderField: "HTTP-Referer")
        request.setValue("Shiguang Planner", forHTTPHeaderField: "X-Title")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw HealthError.aiRequestFailed("网络请求失败：\(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw HealthError.aiRequestFailed("未收到有效的服务器响应。")
        }

        if !(200...299).contains(http.statusCode) {
            let apiMessage = extractAPIError(from: data)
            switch http.statusCode {
            case 401, 403:
                throw HealthError.aiRequestFailed("OpenRouter API Key 无效或无权限（\(http.statusCode)）\(apiMessage.isEmpty ? "" : "：\(apiMessage)")")
            case 402:
                throw HealthError.aiRequestFailed("OpenRouter 余额不足（402）\(apiMessage.isEmpty ? "" : "：\(apiMessage)")")
            case 404:
                throw HealthError.aiRequestFailed("所选模型不可用（404），请重新选择模型\(apiMessage.isEmpty ? "" : "：\(apiMessage)")")
            case 429:
                throw HealthError.aiRequestFailed("请求过于频繁或限流（429）\(apiMessage.isEmpty ? "" : "：\(apiMessage)")")
            default:
                throw HealthError.aiRequestFailed("OpenRouter 返回错误（\(http.statusCode)）\(apiMessage.isEmpty ? "" : "：\(apiMessage)")")
            }
        }

        return try HealthAnalytics.parseChatCompletionEnvelope(data)
    }

    private static func extractAPIError(from data: Data) -> String {
        struct ErrorWrapper: Decodable {
            struct Inner: Decodable { let message: String? }
            let error: Inner?
            let message: String?
            let msg: String?
        }
        if let decoded = try? JSONDecoder().decode(ErrorWrapper.self, from: data) {
            return (decoded.error?.message ?? decoded.message ?? decoded.msg ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(data: data.prefix(120), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
