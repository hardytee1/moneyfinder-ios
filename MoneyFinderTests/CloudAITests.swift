import FoundationModels
import UIKit
import XCTest
@testable import MoneyFinder

/// Cloud services are exercised against a stubbed network. No test contacts a provider.
@MainActor
final class CloudAITests: XCTestCase {
    private var session: URLSession!
    private let paidReceipt = #"{"amount":"IDR 125.000","normalizedAmount":"125000","currency":"IDR","merchant":"Sample Shop","dateText":"2026-10-28","category":"shopping","isPurchase":true}"#

    override func setUp() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: configuration)
        StubProtocol.reset()
    }

    // MARK: Requests

    func testClaudeRequestUsesStructuredOutputAndKeepsKeyInHeader() async throws {
        StubProtocol.replies = [.init(body: claudeReply(paidReceipt))]
        let reading = try await read([AIService(provider: .anthropic)])
        XCTAssertTrue(reading.usedImage)
        XCTAssertEqual(reading.fields.normalizedAmount, "125000")
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertEqual(request.url, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.headers["x-api-key"], "test-key")
        XCTAssertEqual(request.headers["anthropic-version"], "2026-10-21")
        XCTAssertEqual(request.headers["anthropic-beta"], "server-side-fallback-2026-07-01")
        XCTAssertEqual(request.body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(request.body["fallbacks"] as? String, "default")
        let output = try XCTUnwrap(request.body["output_config"] as? [String: Any])
        XCTAssertEqual(output["effort"] as? String, "low")
        let format = try XCTUnwrap(output["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        XCTAssertEqual((format["schema"] as? [String: Any])?["additionalProperties"] as? Bool, false)
        let content = try XCTUnwrap((request.body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["image", "text"])
        XCTAssertTrue((content[1]["text"] as? String)?.contains("Total IDR 125.000") == true)
    }

    func testOlderClaudeModelsDoNotReceiveUnsupportedOptions() async throws {
        var service = AIService(provider: .anthropic)
        service.model = "claude-haiku-4-5"
        StubProtocol.replies = [.init(body: claudeReply(paidReceipt))]
        _ = try await read([service])
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertNil(request.headers["anthropic-beta"])
        XCTAssertNil(request.body["fallbacks"])
        XCTAssertNil((request.body["output_config"] as? [String: Any])?["effort"])
    }

    func testOpenAIRequestUsesStrictSchema() async throws {
        StubProtocol.replies = [.init(body: openAIReply(paidReceipt))]
        _ = try await read([AIService(provider: .openAI)])
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertEqual(request.url, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(request.headers["Authorization"], "Bearer test-key")
        let format = try XCTUnwrap(request.body["response_format"] as? [String: Any])
        let schema = try XCTUnwrap(format["json_schema"] as? [String: Any])
        XCTAssertEqual(schema["strict"] as? Bool, true)
        // Strict mode requires every property to be listed as required.
        let object = try XCTUnwrap(schema["schema"] as? [String: Any])
        XCTAssertEqual(Set(object["required"] as? [String] ?? []), Set((object["properties"] as? [String: Any] ?? [:]).keys))
    }

    func testGeminiRequestConvertsSchemaAndKeepsKeyOutOfURL() async throws {
        let reply: [String: Any] = ["candidates": [["finishReason": "STOP", "content": ["parts": [["text": paidReceipt]]]]]]
        StubProtocol.replies = [.init(body: reply)]
        let reading = try await read([AIService(provider: .gemini)])
        XCTAssertEqual(reading.fields.merchant, "Sample Shop")
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertFalse(request.url.contains("test-key"))
        XCTAssertEqual(request.headers["x-goog-api-key"], "test-key")
        let schema = try XCTUnwrap((request.body["generationConfig"] as? [String: Any])?["responseSchema"] as? [String: Any])
        XCTAssertEqual(schema["type"] as? String, "OBJECT")
        XCTAssertNil(schema["additionalProperties"])
        XCTAssertEqual(((schema["properties"] as? [String: Any])?["isPurchase"] as? [String: Any])?["type"] as? String, "BOOLEAN")
    }

    func testCustomServerWithoutSchemaSupportIsAskedInWords() async throws {
        StubProtocol.replies = [.init(status: 400, body: ["error": "response_format unsupported"]),
                                .init(body: openAIReply("Here you go:\n```json\n\(paidReceipt)\n```"))]
        let reading = try await read([customServer()], key: "")
        XCTAssertEqual(reading.fields.amount, "IDR 125.000")
        XCTAssertEqual(StubProtocol.requests.count, 2)
        XCTAssertNil(StubProtocol.requests[0].headers["Authorization"])
        XCTAssertEqual((StubProtocol.requests[1].body["response_format"] as? [String: Any])?["type"] as? String, "json_object")
    }

    // MARK: Order and failures

    func testFailedServiceMovesToTheNextInOrder() async throws {
        StubProtocol.replies = [.init(status: 401, body: ["error": ["message": "bad key"]]), .init(body: openAIReply(paidReceipt))]
        let reading = try await read([AIService(provider: .anthropic), AIService(provider: .openAI)])
        XCTAssertEqual(reading.service.provider, .openAI)
        XCTAssertEqual(StubProtocol.requests.map { URL(string: $0.url)?.host() }, ["api.anthropic.com", "api.openai.com"])
    }

    func testRejectedImageIsRetriedOnceWithTextOnly() async throws {
        StubProtocol.replies = [.init(status: 400, body: ["error": ["message": "no images"]]), .init(body: claudeReply(paidReceipt))]
        let reading = try await read([AIService(provider: .anthropic)])
        XCTAssertFalse(reading.usedImage)
        let content = (StubProtocol.requests[1].body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]
        XCTAssertEqual(content?.map { $0["type"] as? String }, ["text"])
    }

    func testRateLimitDoesNotRepeatTheSameService() async throws {
        StubProtocol.replies = [.init(status: 429, body: ["error": ["message": "slow down"]])]
        do { _ = try await read([AIService(provider: .anthropic)]); XCTFail("Expected a failure") }
        catch { XCTAssertTrue(error.localizedDescription.contains("rate limit"), error.localizedDescription) }
        XCTAssertEqual(StubProtocol.requests.count, 1)
    }

    func testFailureMessageNeverRepeatsServerText() async throws {
        StubProtocol.replies = [.init(status: 400, body: ["error": ["message": "private receipt contents"]]),
                                .init(status: 400, body: ["error": ["message": "private receipt contents"]]),
                                .init(body: ["stop_reason": "refusal", "content": []])]
        do {
            _ = try await read([AIService(provider: .openAI), AIService(provider: .anthropic)])
            XCTFail("Expected a failure")
        } catch {
            XCTAssertTrue(error is AIServicesFailure)
            XCTAssertFalse(error.localizedDescription.contains("private"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("OpenAI"))
            XCTAssertTrue(error.localizedDescription.contains("declined"))
        }
    }

    func testStoppingDoesNotTryTheNextService() async throws {
        StubProtocol.replies = [.init(body: claudeReply(paidReceipt), hangs: true), .init(body: openAIReply(paidReceipt))]
        let reading = Task { try await read([AIService(provider: .anthropic), AIService(provider: .openAI)]) }
        while StubProtocol.requests.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        reading.cancel()
        do { _ = try await reading.value; XCTFail("Expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertEqual(StubProtocol.requests.count, 1)
    }

    // MARK: Untrusted output

    func testCloudFieldsPassTheSameChecksAsOnDeviceFields() throws {
        func draft(_ json: String) throws -> ImportDraft {
            var capture = ImportDraft(fingerprint: "cloud")
            capture.source = .capture
            capture.automaticSaveAllowed = true
            capture.recognizedText = "Sample Shop\nTotal IDR 125.000"
            return ScreenshotExtraction.applying(try decode(json), to: capture, source: "Suggestions from your AI service, Claude.")
        }
        let good = try draft(paidReceipt)
        XCTAssertEqual(good.amount, "125000")
        XCTAssertTrue(good.message.contains("Claude"))
        XCTAssertFalse(good.message.contains("On-device"))
        XCTAssertTrue(ImportExpenseCommit.automaticallyEligible(good))

        // IDR 125.000 read as 125: the printed total wins and the capture is never saved automatically.
        let misread = try draft(paidReceipt.replacingOccurrences(of: #""125000""#, with: #""125""#))
        XCTAssertEqual(misread.amount, "125000")
        XCTAssertTrue(misread.amountNeedsReview)
        XCTAssertFalse(ImportExpenseCommit.automaticallyEligible(misread))

        let unpaid = try draft(paidReceipt.replacingOccurrences(of: "true", with: "false"))
        XCTAssertFalse(ImportExpenseCommit.automaticallyEligible(unpaid))
    }

    func testLooseRepliesAreReadConservatively() throws {
        let sparse = try decode(#"{"amount":null,"normalizedAmount":60.000,"category":"Food"}"#)
        XCTAssertEqual(sparse.normalizedAmount, "", "A bare number without the printed total can't be checked")
        XCTAssertEqual(sparse.category, "food")
        XCTAssertFalse(sparse.isPurchase)
        XCTAssertEqual(sparse.timeText, "")
        let number = try decode(#"{"amount":"USD 12.50","normalizedAmount":12.50,"currency":"USD","timeText":"14:05"}"#)
        XCTAssertEqual(number.normalizedAmount, "12.5")
        XCTAssertEqual(number.timeText, "14:05")
    }

    func testCloudSchemaMatchesOnDeviceFields() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Requires Foundation Models schema") }
        let onDevice = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ScreenshotFields.generationSchema)) as? [String: Any])
        let expected = try XCTUnwrap(onDevice["properties"] as? [String: [String: Any]])
        let cloud = try XCTUnwrap(CloudScreenshotFields.schema["properties"] as? [String: [String: Any]])
        XCTAssertEqual(Set(cloud.keys), Set(expected.keys))
        for (name, field) in expected {
            XCTAssertEqual(cloud[name]?["type"] as? String, field["type"] as? String, name)
            XCTAssertEqual(cloud[name]?["description"] as? String, field["description"] as? String, name)
        }
    }

    // MARK: Stored services

    func testKeysLiveInTheKeychainAndOrderSurvivesReload() throws {
        let suite = "CloudAITests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let keychain = Keychain(service: suite)
        let store = AIKeyStore(defaults: defaults, keychain: keychain)
        defer {
            store.services.forEach(store.delete)
            defaults.removePersistentDomain(forName: suite)
        }
        let claude = AIService(provider: .anthropic), openAI = AIService(provider: .openAI)
        try store.save(claude, secret: " synthetic-claude-1234 ")
        try store.save(openAI, secret: "synthetic-openai-5678")
        store.move(from: IndexSet(integer: 1), to: 0)

        let reloaded = AIKeyStore(defaults: defaults, keychain: keychain)
        XCTAssertEqual(reloaded.usableServices.map(\.id), [openAI.id, claude.id])
        XCTAssertEqual(reloaded.secret(for: claude), "synthetic-claude-1234")
        XCTAssertEqual(reloaded.services.last?.keyHint, "1234")
        let stored = String(data: try XCTUnwrap(defaults.data(forKey: "aiServices")), encoding: .utf8) ?? ""
        XCTAssertFalse(stored.contains("synthetic"), "Keys must never be written to preferences")

        reloaded.setEnabled(false, for: openAI)
        XCTAssertEqual(reloaded.usableServices.map(\.id), [claude.id])
        reloaded.delete(claude)
        XCTAssertNil(keychain.read(account: claude.id.uuidString))
        XCTAssertTrue(reloaded.usableServices.isEmpty)
    }

    func testIncompleteServicesAreNeverUsed() throws {
        let suite = "CloudAITests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = AIKeyStore(defaults: defaults, keychain: Keychain(service: suite))
        defer {
            store.services.forEach(store.delete)
            defaults.removePersistentDomain(forName: suite)
        }
        try store.save(AIService(provider: .anthropic), secret: "")
        for address in ["", "localhost:1234/v1", "ftp://example.com"] {
            var server = customServer()
            server.baseURL = address
            try store.save(server, secret: "")
        }
        XCTAssertTrue(store.usableServices.isEmpty)
        try store.save(customServer(), secret: "")
        XCTAssertEqual(store.usableServices.count, 1, "A custom server may run without a key")
    }

    // MARK: Helpers

    private func read(_ services: [AIService], key: String = "test-key") async throws -> CloudReading {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        return try await AIRouter.readScreenshot(instructions: "Synthetic instructions", text: "Sample Shop\nTotal IDR 125.000",
                                                 image: image, services: services, key: { _ in key }, session: session)
    }
    private func customServer() -> AIService {
        var service = AIService(provider: .openAICompatible)
        service.model = "local-model"
        service.baseURL = "http://127.0.0.1:1234/v1/"
        return service
    }
    private func decode(_ json: String) throws -> CloudScreenshotFields {
        try JSONDecoder().decode(CloudScreenshotFields.self, from: Data(json.utf8))
    }
    private func claudeReply(_ text: String) -> [String: Any] {
        ["stop_reason": "end_turn", "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": text]]]
    }
    private func openAIReply(_ text: String) -> [String: Any] {
        ["choices": [["finish_reason": "stop", "message": ["role": "assistant", "content": text]]]]
    }
}

/// Answers requests from a queue and records what was sent.
private final class StubProtocol: URLProtocol {
    struct Reply {
        var status = 200
        var body: [String: Any]
        var hangs = false
    }
    struct Sent {
        var url: String
        var headers: [String: String]
        var body: [String: Any]
    }
    private static let lock = NSLock()
    private static var _replies: [Reply] = []
    private static var _requests: [Sent] = []
    static var replies: [Reply] {
        get { lock.withLock { _replies } }
        set { lock.withLock { _replies = newValue } }
    }
    static var requests: [Sent] { lock.withLock { _requests } }
    static func reset() { lock.withLock { _replies = []; _requests = [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
            stream.close()
        }
        let sent = Sent(url: request.url?.absoluteString ?? "", headers: request.allHTTPHeaderFields ?? [:],
                        body: (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
        let reply = Self.lock.withLock { () -> Reply? in
            Self._requests.append(sent)
            return Self._replies.isEmpty ? nil : Self._replies.removeFirst()
        }
        guard let reply else { client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)); return }
        guard !reply.hangs else { return }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply.body))
        client?.urlProtocolDidFinishLoading(self)
    }
}
