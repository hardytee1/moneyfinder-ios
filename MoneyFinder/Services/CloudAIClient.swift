import Foundation

struct CloudAIRequest {
    var instructions: String
    var prompt: String
    /// JPEG to send along, if any.
    var image: Data?
    var schemaName: String
    /// JSON Schema of the expected reply.
    var schema: [String: Any]
}

enum CloudAIError: LocalizedError {
    case invalidAddress
    case http(status: Int, message: String)
    case refused
    case truncated
    case emptyReply
    case unreadableReply
    case network(String)

    /// Includes the server's own words. Show it only while the user is checking a key.
    var errorDescription: String? {
        switch self {
        case .http(_, let message) where !message.isEmpty: "\(summary) (\(message))"
        case .network(let message): message
        default: summary
        }
    }

    /// Fixed wording that is safe to store with a draft: never the server's text, which could echo the request.
    var summary: String {
        switch self {
        case .invalidAddress: "the server address isn’t valid"
        case .http(let status, _):
            switch status {
            case 401, 403: "the API key was rejected"
            case 404: "the model or address wasn’t found"
            case 429: "rate limit or quota reached"
            case 500...: "the service is having problems"
            default: "the request was rejected, error \(status)"
            }
        case .refused: "the model declined this document"
        case .truncated: "the reply was cut off"
        case .emptyReply: "the reply was empty"
        case .unreadableReply: "the reply wasn’t in the expected format"
        case .network: "couldn’t connect"
        }
    }

    var isBadRequest: Bool {
        if case .http(let status, _) = self { return status == 400 || status == 422 }
        return false
    }
}

/// Talks to the cloud providers and returns the model's JSON reply as text.
enum CloudAIClient {
    private static let timeout: TimeInterval = 60

    /// Keeps receipts and replies out of the on-disk URL cache.
    static let privateSession = URLSession(configuration: .ephemeral)

    static func generateJSON(_ request: CloudAIRequest, service: AIService, key: String,
                             session: URLSession = privateSession) async throws -> String {
        switch service.provider {
        case .anthropic: try await claude(request, service: service, key: key, session: session)
        case .openAI, .openAICompatible: try await openAI(request, service: service, key: key, session: session)
        case .gemini: try await gemini(request, service: service, key: key, session: session)
        }
    }

    /// Model IDs the key can use. Also proves the key works.
    static func availableModels(service: AIService, key: String, session: URLSession = privateSession) async throws -> [String] {
        let base = service.resolvedBaseURL
        switch service.provider {
        case .anthropic:
            var request = try urlRequest("\(base)/models?limit=100", method: "GET")
            claudeHeaders(&request, key: key)
            let json = try await send(request, session: session)
            return ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        case .openAI, .openAICompatible:
            var request = try urlRequest("\(base)/models", method: "GET")
            if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            let json = try await send(request, session: session)
            var ids = ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
            if service.provider == .openAI {
                // The list also holds embedding, speech and image models that can't answer here.
                let skip = ["embedding", "tts", "whisper", "dall-e", "image", "audio", "realtime", "transcribe", "moderation", "search", "instruct", "babbage", "davinci"]
                ids = ids.filter { id in (id.hasPrefix("gpt-") || id.hasPrefix("o") || id.hasPrefix("chatgpt")) && !skip.contains { id.contains($0) } }
            }
            return ids.sorted(by: >)
        case .gemini:
            var request = try urlRequest("\(base)/models?pageSize=200", method: "GET")
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            let json = try await send(request, session: session)
            return ((json["models"] as? [[String: Any]]) ?? []).compactMap { model in
                guard let name = model["name"] as? String, name.contains("gemini"),
                      (model["supportedGenerationMethods"] as? [String] ?? []).contains("generateContent") else { return nil }
                return name.hasPrefix("models/") ? String(name.dropFirst(7)) : name
            }
            .sorted(by: >)
        }
    }

    // MARK: - Claude (Anthropic Messages API)

    private static func claudeHeaders(_ request: inout URLRequest, key: String) {
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
    }

    private static func claude(_ r: CloudAIRequest, service: AIService, key: String, session: URLSession) async throws -> String {
        var request = try urlRequest("\(service.resolvedBaseURL)/messages", method: "POST")
        claudeHeaders(&request, key: key)

        var content: [[String: Any]] = []
        if let image = r.image {
            content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString()]])
        }
        content.append(["type": "text", "text": r.prompt])

        let model = service.model.trimmed
        var outputConfig: [String: Any] = ["format": ["type": "json_schema", "schema": r.schema]]
        // A short transcription; low effort keeps the wait on a phone short.
        if ClaudeModel.supportsEffort(model) { outputConfig["effort"] = "low" }
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": r.instructions,
            "messages": [["role": "user", "content": content]],
            "output_config": outputConfig
        ]
        if ClaudeModel.supportsFallbacks(model) {
            // If a safety classifier declines, the API retries on a suitable fallback model in the same call.
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await send(request, session: session)
        switch json["stop_reason"] as? String {
        case "refusal": throw CloudAIError.refused
        case "max_tokens": throw CloudAIError.truncated
        default: break
        }
        let text = ((json["content"] as? [[String: Any]]) ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.trimmed.isEmpty else { throw CloudAIError.emptyReply }
        return text
    }

    // MARK: - OpenAI Chat Completions (and compatible servers)

    private static func openAI(_ r: CloudAIRequest, service: AIService, key: String, session: URLSession) async throws -> String {
        var userContent: [[String: Any]] = [["type": "text", "text": r.prompt]]
        if let image = r.image {
            userContent.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(image.base64EncodedString())"]])
        }

        func makeRequest(strictSchema: Bool) throws -> URLRequest {
            var request = try urlRequest("\(service.resolvedBaseURL)/chat/completions", method: "POST")
            if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            var system = r.instructions
            let format: [String: Any]
            if strictSchema {
                format = ["type": "json_schema", "json_schema": ["name": r.schemaName, "strict": true, "schema": r.schema]]
            } else {
                // Servers without schema support still get the shape, in words.
                let schemaText = (try? JSONSerialization.data(withJSONObject: r.schema, options: [.sortedKeys]))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? ""
                system += "\n\nReply with only a JSON object that matches this JSON Schema:\n\(schemaText)"
                format = ["type": "json_object"]
            }
            let body: [String: Any] = [
                "model": service.model.trimmed,
                "messages": [["role": "system", "content": system], ["role": "user", "content": userContent]],
                "response_format": format
            ]
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            return request
        }

        let json: [String: Any]
        do {
            json = try await send(try makeRequest(strictSchema: true), session: session)
        } catch let error as CloudAIError where error.isBadRequest && (service.provider == .openAICompatible || "\(error)".contains("response_format")) {
            json = try await send(try makeRequest(strictSchema: false), session: session)
        }

        guard let choice = (json["choices"] as? [[String: Any]])?.first, let message = choice["message"] as? [String: Any] else {
            throw CloudAIError.emptyReply
        }
        if let refusal = message["refusal"] as? String, !refusal.isEmpty { throw CloudAIError.refused }
        switch choice["finish_reason"] as? String {
        case "length": throw CloudAIError.truncated
        case "content_filter": throw CloudAIError.refused
        default: break
        }
        guard let text = message["content"] as? String, !text.trimmed.isEmpty else { throw CloudAIError.emptyReply }
        return text
    }

    // MARK: - Gemini (generateContent)

    private static func gemini(_ r: CloudAIRequest, service: AIService, key: String, session: URLSession) async throws -> String {
        var model = service.model.trimmed
        if model.hasPrefix("models/") { model.removeFirst(7) }
        guard let escaped = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { throw CloudAIError.invalidAddress }
        var request = try urlRequest("\(service.resolvedBaseURL)/models/\(escaped):generateContent", method: "POST")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")

        var parts: [[String: Any]] = [["text": r.prompt]]
        if let image = r.image {
            parts.append(["inlineData": ["mimeType": "image/jpeg", "data": image.base64EncodedString()]])
        }
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": r.instructions]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["responseMimeType": "application/json", "responseSchema": geminiSchema(r.schema)]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await send(request, session: session)
        guard let candidate = (json["candidates"] as? [[String: Any]])?.first else {
            if (json["promptFeedback"] as? [String: Any])?["blockReason"] != nil { throw CloudAIError.refused }
            throw CloudAIError.emptyReply
        }
        switch candidate["finishReason"] as? String {
        case "SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII", "RECITATION": throw CloudAIError.refused
        case "MAX_TOKENS": throw CloudAIError.truncated
        default: break
        }
        let text = (((candidate["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? [])
            .filter { ($0["thought"] as? Bool) != true }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.trimmed.isEmpty else { throw CloudAIError.emptyReply }
        return text
    }

    /// Gemini's response schema uses OpenAPI-style upper-case types and has no `additionalProperties`.
    static func geminiSchema(_ schema: [String: Any]) -> [String: Any] {
        var node = schema
        node.removeValue(forKey: "additionalProperties")
        if let type = node["type"] as? String { node["type"] = type.uppercased() }
        if let properties = node["properties"] as? [String: [String: Any]] { node["properties"] = properties.mapValues(geminiSchema) }
        if let items = node["items"] as? [String: Any] { node["items"] = geminiSchema(items) }
        return node
    }

    // MARK: - HTTP

    private static func urlRequest(_ address: String, method: String) throws -> URLRequest {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { throw CloudAIError.invalidAddress }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private static func send(_ request: URLRequest, session: URLSession) async throws -> [String: Any] {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            // Stopping must never look like a failure that moves on to the next service.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw CloudAIError.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            let error = json?["error"]
            let message = (error as? [String: Any])?["message"] as? String ?? error as? String ?? ""
            throw CloudAIError.http(status: status, message: message)
        }
        guard let json else { throw CloudAIError.unreadableReply }
        return json
    }
}

/// Which request options a Claude model accepts, read from its ID.
enum ClaudeModel {
    private static func version(_ model: String) -> (family: String, major: Int, minor: Int)? {
        guard let regex = try? NSRegularExpression(pattern: "^claude-(opus|sonnet|haiku|fable|mythos)-(\\d+)(?:-(\\d{1,2}))?(?:-|$)"),
              let m = regex.firstMatch(in: model, range: NSRange(model.startIndex..., in: model)),
              let family = Range(m.range(at: 1), in: model), let major = Range(m.range(at: 2), in: model) else { return nil }
        let minor = Range(m.range(at: 3), in: model).flatMap { Int(model[$0]) } ?? 0
        return (String(model[family]), Int(model[major]) ?? 0, minor)
    }

    /// `output_config.effort`: Claude 4.5 Opus, 4.6 and later.
    static func supportsEffort(_ model: String) -> Bool {
        guard let v = version(model) else { return false }
        if v.major >= 5 { return true }
        return v.major == 4 && (v.minor >= 6 || (v.family == "opus" && v.minor == 5))
    }

    /// Server-side refusal fallbacks (`fallbacks: "default"`).
    static func supportsFallbacks(_ model: String) -> Bool {
        ["claude-fable-5-2", "claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5"].contains(model)
    }
}
