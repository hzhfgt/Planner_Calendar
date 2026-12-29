import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum MealAIService {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 90
        return URLSession(configuration: config)
    }()

    // Cap the entire upload + generation, not just the gap between received bytes.
    private static let photoSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config)
    }()

    #if canImport(UIKit)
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
    #endif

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

    private static func mealMessages(photoData: Data?, description: String) throws -> [[String: Any]] {
        let cleanDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if photoData?.isEmpty ?? cleanDescription.isEmpty {
            throw HealthError.aiRequestFailed("缺少餐食照片或描述，请重新添加。")
        }

        var systemPrompt = """
        你是一名专业、克制的营养估算助手。请根据用户提供的餐食照片和/或文字描述，估算这顿饭的总热量（千卡 kcal）及主要食物构成。
        请严格只输出一个 JSON 对象，不要输出多余说明或 Markdown 标记，格式如下：
        {
          "title": "简短中文菜名（不超过14字）",
          "calories": 520,
          "protein_g": 30,
          "carbs_g": 55,
          "fat_g": 20,
          "items": [
            {"name": "食物名及估算份量", "calories": 280},
            {"name": "另一食物及估算份量", "calories": 240}
          ],
          "note": "一句话简短估算依据（不超过30字）"
        }
        要求：calories、protein_g、carbs_g、fat_g 均为非负整数；items 列出 1-5 项主要食材及各自估算热量，合计与 calories 一致。
        """

        let userContent: Any
        if let photoData {
            systemPrompt += """

            优先采用用户说明和包装上的份量、营养标签；结合照片估算实际食用份量，计入可见酱料和烹调用油，不重复计算。输出前核对各项热量之和。若无法识别餐食，返回空 items，不要编造。
            """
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

        return [
            ["role": "system", "content": systemPrompt],
            ["role": "user", "content": userContent],
        ]
    }

    static func analyzeMeal(
        photoData: Data?,
        description: String,
        config: AIConfig,
        apiKey: String,
        transport: Transport? = nil,
        onFallback: @MainActor @Sendable (String) -> Void = { _ in }
    ) async throws -> AIMealAnalysis {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw HealthError.missingAPIKey }
        let messages = try mealMessages(photoData: photoData, description: description)
        let isPhoto = photoData != nil
        let models = [AIConfig.normalizeModelID(config.model)] + (isPhoto ? config.photoFallbacks.map(\.id) : [])
        let client = models.count > 1 ? photoSession : session
        let send: Transport = transport ?? { try await client.data(for: $0) }
        for (index, model) in models.enumerated() {
            try Task.checkCancellation()
            if index > 0 { await onFallback(model) }
            var body: [String: Any] = ["model": model, "messages": messages]
            if index == 0, let reasoning = config.thinkingEffort.reasoningPayload {
                body["reasoning"] = reasoning
            }
            // Custom primary models may not support JSON Schema.
            if isPhoto, model == "google/gemini-4-neon" || AIConfig.photoAlternatives.contains(where: { $0.id == model }) {
                body["response_format"] = photoResponseFormat
            }
            var response: HTTPURLResponse?
            do {
                let (data, http) = try await sendChatRequest(apiKey: trimmedKey, body: body, transport: send)
                response = http
                try Task.checkCancellation()
                let content = try HealthAnalytics.parseChatCompletionEnvelope(
                    data, status: http.statusCode, requireFinalAnswer: isPhoto
                )
                return try HealthAnalytics.parseAIResponse(content, requirePhotoDetails: isPhoto)
            } catch {
                try Task.checkCancellation()
                let delay = fallbackDelay(error, response: response, attempt: index)
                guard index + 1 < models.count, let delay else {
                    if let network = error as? URLError {
                        if network.code == .cancelled { throw CancellationError() }
                        throw HealthError.aiRequestFailed("网络请求失败：\(network.localizedDescription)")
                    }
                    if index > 0, delay != nil {
                        if case HealthError.aiParseFailed = error {
                            throw HealthError.aiParseFailed("已尝试 \(index + 1) 个模型，请补充食物和份量后重试。")
                        }
                        throw HealthError.aiRequestFailed("已尝试 \(index + 1) 个模型，服务暂不可用，请稍后重试。")
                    }
                    throw error
                }
                if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            }
        }
        throw HealthError.aiRequestFailed("识别失败，请稍后重试。")
    }

    private static var photoResponseFormat: [String: Any] {
        let integer = ["type": "integer"]
        let string = ["type": "string"]
        let item: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "properties": ["name": string, "calories": integer],
            "required": ["name", "calories"],
        ]
        let fields: [String: Any] = [
            "title": string, "calories": integer, "protein_g": integer,
            "carbs_g": integer, "fat_g": integer, "note": string,
            "items": ["type": "array", "items": item],
        ]
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "properties": fields, "required": fields.keys.sorted(),
        ]
        return ["type": "json_schema", "json_schema": ["name": "meal", "strict": true, "schema": schema]]
    }

    // nil stops the chain. Change models immediately for model-specific failures;
    // give the shared connection a moment to recover for transient outages.
    private static func fallbackDelay(_ error: Error, response: HTTPURLResponse?, attempt: Int) -> TimeInterval? {
        let backoff = 0.5 * pow(2.0, Double(attempt))
        if let network = error as? URLError {
            switch network.code {
            case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
                 .dnsLookupFailed, .badServerResponse:
                return backoff
            case .notConnectedToInternet: return attempt == 0 ? 1 : nil
            default: return nil
            }
        }
        if let api = error as? OpenRouterError {
            guard response?.value(forHTTPHeaderField: "X-Should-Retry")?.lowercased() != "false",
                  !["authentication", "content_policy_violation", "refusal", "invalid_image", "image_not_found"].contains(api.type)
            else { return nil }
            let message = api.message.lowercased()
            switch api.code {
            case 0:
                let permanent = ["api key", "api_key", "unauthorized", "insufficient credits", "insufficient balance", "forbidden"]
                return permanent.contains(where: { message.contains($0) }) ? nil : 0
            case 401, 402: return nil
            case 403: return api.isRegional ? 0 : nil
            case 400, 422:
                return api.isRegional || ["model", "vision", "image input", "reasoning", "response_format", "json_schema"]
                    .contains(where: { message.contains($0) }) ? 0 : nil
            case 404, 410: return 0
            case 408, 429, 500...599:
                var delay = backoff
                if let header = response?.value(forHTTPHeaderField: "Retry-After") {
                    guard let seconds = Double(header), seconds.isFinite else { return nil }
                    delay = max(delay, seconds)
                } else if api.code == 429, let reset = response?.value(forHTTPHeaderField: "X-RateLimit-Reset"),
                          let millis = Double(reset) {
                    delay = max(delay, millis / 1000 - Date().timeIntervalSince1970)
                }
                return delay <= 5 ? delay : nil
            default: return nil
            }
        }
        // A successful HTTP exchange can still yield malformed or inconsistent output.
        if let health = error as? HealthError {
            switch health {
            case .aiParseFailed, .aiRequestFailed: return 0
            default: break
            }
        }
        return nil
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
        let (data, http) = try await sendChatRequest(apiKey: trimmedKey, body: body) {
            try await session.data(for: $0)
        }
        _ = try HealthAnalytics.parseChatCompletionEnvelope(data, status: http.statusCode)
        let effortSuffix = config.thinkingEffort == .auto ? "" : " · Thinking: \(config.thinkingEffort.label)"
        return "连接成功（\(model)\(effortSuffix)）"
    }

    private static func sendChatRequest(
        apiKey: String,
        body: [String: Any],
        transport: Transport
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: AIConfig.openRouterChatURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("https://shiguangplanner.local", forHTTPHeaderField: "HTTP-Referer")
        request.setValue("Shiguang Planner", forHTTPHeaderField: "X-Title")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        try Task.checkCancellation()
        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else {
            throw HealthError.aiRequestFailed("未收到有效的服务器响应。")
        }
        return (data, http)
    }
}
