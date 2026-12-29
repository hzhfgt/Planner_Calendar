// swiftc ios/Planner/Health/{HealthModels,MealAIService}.swift tests/meal-ai.swift -o /tmp/planner-meal-ai
import Foundation

private func expect(_ condition: Bool, _ message: String) {
    if !condition { fatalError(message) }
}

private let photo = Data([0xff, 0xd8, 0xff, 0xd9])
private let neon = AIConfig(model: "google/gemini-4-neon", thinkingEffort: .medium)
private let meal = #"{"title":"吐司","calories":120,"protein_g":4,"carbs_g":17,"fat_g":4,"items":[{"name":"吐司一片","calories":120}],"note":"一片约 40g"}"#

private enum Reply: Sendable {
    case http(Int, String, headers: [String: String] = [:])
    case network(URLError.Code)

    static func completion(_ text: String, field: String = "content", finish: String = "stop") -> Reply {
        let data = try! JSONSerialization.data(withJSONObject: [
            "choices": [["message": [field: text], "finish_reason": finish]],
        ])
        return .http(200, String(decoding: data, as: UTF8.self))
    }
}

private actor StubRouter {
    var requests: [URLRequest] = []
    var replies: [Reply]

    init(_ replies: [Reply]) { self.replies = replies }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        expect(request.url == AIConfig.openRouterChatURL, "only the OpenRouter chat endpoint is used")
        expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key", "same key for every attempt")
        requests.append(request)
        expect(!replies.isEmpty, "unexpected extra request")
        switch replies.removeFirst() {
        case let .network(code): throw URLError(code)
        case let .http(status, body, headers):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
            return (Data(body.utf8), response)
        }
    }

    nonisolated func recognize(_ config: AIConfig = neon, image: Data? = photo, key: String = " test-key ",
                               onFallback: @MainActor @Sendable (String) -> Void = { _ in }) async throws -> AIMealAnalysis {
        try await MealAIService.analyzeMeal(
            photoData: image, description: "只吃了一片", config: config, apiKey: key,
            transport: { try await self.send($0) }, onFallback: onFallback
        )
    }
}

@main
private enum MealAITests {
    @MainActor
    static func main() async throws {
        let legacy = try JSONDecoder().decode(AIConfig.self, from: Data(#"{"model":"google/gemini-4-neon"}"#.utf8))
        let alternatives = ["openai/gpt-6.2-sol", "qwen/qwen4-max"]
        expect(legacy.photoFallbacks.map(\.id) == alternatives, "existing installations get backups automatically")
        let custom = AIConfig(model: " qwen/qwen4-max:nitro ")
        expect(custom.photoFallbacks.map(\.id) == [alternatives[0]], "do not retry a primary variant")
        var disabled = neon
        disabled.photoFallbackEnabled = false
        expect(try JSONDecoder().decode(AIConfig.self, from: JSONEncoder().encode(disabled)) == disabled, "opt-out persists")

        let primary = StubRouter([.completion(meal)])
        expect(try await primary.recognize().calories == 120, "primary success ends the chain")
        let preferred = StubRouter([.completion(meal)])
        _ = try await preferred.recognize(AIConfig(model: "gpt-4o"))
        let preferredBody = try JSONSerialization.jsonObject(with: await preferred.requests[0].httpBody!) as! [String: Any]
        expect(preferredBody["model"] as? String == "openai/gpt-4o", "keep the user's preferred model")
        expect(preferredBody["response_format"] == nil, "do not assume schema support for other models")
        let regional = StubRouter([
            .http(403, #"{"error":{"message":"This model is not available in your region."}}"#),
            .http(200, #"{"error":{"code":404,"message":"No endpoints found"}}"#),
            .completion(meal),
        ])
        var switched: [String] = []
        let result = try await regional.recognize { switched.append($0) }
        expect(result.calories == 120 && result.items.count == 1 && result.proteinG == 4, "return the first complete result")
        expect(switched == alternatives, "notify the UI in fallback order")
        let bodies = try await regional.requests.map { try JSONSerialization.jsonObject(with: $0.httpBody!) as! [String: Any] }
        expect(bodies.map { $0["model"] as! String } == [neon.model] + alternatives, "one attempt per model")
        let messages = bodies[0]["messages"] as! NSArray
        let parts = (messages[1] as! NSDictionary)["content"] as! [[String: Any]]
        expect((parts[0]["text"] as? String)?.contains("只吃了一片") == true, "description preserved")
        expect((parts[1]["image_url"] as? [String: String])?["url"] == "data:image/jpeg;base64," + photo.base64EncodedString(), "original JPEG")
        for (index, body) in bodies.enumerated() {
            expect(body["messages"] as! NSArray == messages, "no photo, prompt or description changes")
            expect((body["reasoning"] != nil) == (index == 0), "custom thinking settings only sent to the primary")
            expect((body["response_format"] as? [String: Any])?["type"] as? String == "json_schema", "structured meal output")
        }

        let recoverable: [Reply] = [
            .network(.timedOut), .network(.networkConnectionLost),
            .http(429, "{}"), .http(502, "{}"),
            .http(403, #"{"error":{"message":"Provider error","metadata":{"raw":"User location is not supported"}}}"#),
            .http(400, #"{"error":{"message":"This model does not support image input"}}"#),
            .http(200, "<html>bad gateway</html>"), .completion("not JSON"), .completion("{}"),
            .completion(meal, field: "reasoning"), .completion(meal, finish: "length"),
            .completion(meal.replacingOccurrences(of: "120", with: "1e100")),
            .completion(meal.replacingOccurrences(of: "120}", with: "180}")),
            .completion(meal.replacingOccurrences(of: #""fat_g":4"#, with: #""fat_g":-1"#)),
        ]
        for failure in recoverable {
            let router = StubRouter([failure, .completion(meal)])
            expect(try await router.recognize().title == "吐司", "fallback recovers")
            expect(await router.requests.count == 2, "reject unusable primary: \(failure)")
        }

        let terminal: [Reply] = [
            .http(401, "{}"), .http(402, "{}"), .http(403, #"{"error":{"message":"Forbidden"}}"#),
            .http(200, #"{"error":{"message":"Invalid API key"}}"#),
            .http(200, #"{"choices":[{"error":{"code":"402"},"message":{"content":"partial"}}]}"#),
            .http(429, "{}", headers: ["Retry-After": "60"]),
            .http(503, "{}", headers: ["X-Should-Retry": "false"]),
            .completion(meal, finish: "content_filter"),
            .network(.cancelled), .network(.serverCertificateUntrusted),
        ]
        for failure in terminal {
            let router = StubRouter([failure])
            do {
                _ = try await router.recognize()
                fatalError("expected failure: \(failure)")
            } catch {}
        }
        let noKey = StubRouter([])
        do { _ = try await noKey.recognize(key: " "); fatalError("missing key") } catch HealthError.missingAPIKey {}
        let interrupted = StubRouter([.network(.networkConnectionLost)])
        let task = Task { try await interrupted.recognize() }
        while await interrupted.requests.isEmpty { await Task.yield() }
        task.cancel()
        do { _ = try await task.value; fatalError("cancelled request") } catch is CancellationError {}
        let single = StubRouter([.http(404, "{}"), .http(404, "{}")])
        do { _ = try await single.recognize(disabled); fatalError("opt-out") } catch {}
        expect(await single.requests.count == 1, "opt-out sends once")
        do { _ = try await single.recognize(image: nil); fatalError("text only") } catch {}
        let maxAttempts = 1 + alternatives.count
        let exhausted = StubRouter(Array(repeating: .completion("{}"), count: maxAttempts))
        do { _ = try await exhausted.recognize(); fatalError("invalid results must not log zero calories") }
        catch HealthError.aiParseFailed { expect(await exhausted.requests.count == maxAttempts, "bounded attempts") }
        print("MealAITests: all assertions passed")
    }
}
