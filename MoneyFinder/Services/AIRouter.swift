import Foundation
import ImageIO
import UIKit

/// What reads a screenshot's details.
enum AIEngine: Equatable {
    case appleIntelligence
    case service(AIService)
}

/// The fields a cloud service returns. Plain `Codable`, because `@Generable` types need iOS 26.
struct CloudScreenshotFields: Decodable, ScreenshotFieldValues {
    var amount: String
    var normalizedAmount: String
    var currency: String
    var merchant: String
    var dateText: String
    var timeText: String
    var category: String
    var isPurchase: Bool

    enum CodingKeys: String, CodingKey, CaseIterable { case amount, normalizedAmount, currency, merchant, dateText, timeText, category, isPurchase }

    /// Servers without strict schemas can omit fields or change their types. Anything unusable becomes empty.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String { (try? c.decode(String.self, forKey: key)) ?? "" }
        amount = text(.amount)
        normalizedAmount = text(.normalizedAmount)
        // A bare JSON number may already have lost its grouping (60.000 becomes 60), so it only counts
        // alongside the printed text that `ScreenshotExtraction.applying` checks it against.
        if normalizedAmount.isEmpty, !amount.isEmpty, let number = try? c.decode(Decimal.self, forKey: .normalizedAmount) {
            normalizedAmount = "\(number)"
        }
        currency = text(.currency)
        merchant = text(.merchant)
        dateText = text(.dateText)
        timeText = text(.timeText)
        category = text(.category).lowercased()
        isPurchase = (try? c.decode(Bool.self, forKey: .isPurchase)) ?? false
    }

    static var schema: [String: Any] {
        func text(_ description: String) -> [String: Any] { ["type": "string", "description": description] }
        var category = text(ScreenshotFieldGuide.category)
        category["enum"] = ExpenseCategory.allCases.map(\.rawValue)
        return [
            "type": "object",
            "additionalProperties": false,
            "required": CodingKeys.allCases.map(\.rawValue),
            "properties": [
                "amount": text(ScreenshotFieldGuide.amount),
                "normalizedAmount": text(ScreenshotFieldGuide.normalizedAmount),
                "currency": text(ScreenshotFieldGuide.currency),
                "merchant": text(ScreenshotFieldGuide.merchant),
                "dateText": text(ScreenshotFieldGuide.dateText),
                "timeText": text(ScreenshotFieldGuide.timeText),
                "category": category,
                "isPurchase": ["type": "boolean", "description": ScreenshotFieldGuide.isPurchase]
            ] as [String: Any]
        ]
    }
}

struct CloudReading {
    var fields: CloudScreenshotFields
    var service: AIService
    var usedImage: Bool
}

/// Every service the user added was tried and failed.
struct AIServicesFailure: LocalizedError {
    /// One message per service, such as "Claude: the API key was rejected".
    var failures: [(name: String, message: String)]

    var errorDescription: String? {
        if failures.count == 1, let only = failures.first {
            return "\(only.name) couldn’t read this document: \(only.message)."
        }
        return "None of your AI services could read this document (" + failures.map { "\($0.name): \($0.message)" }.joined(separator: "; ") + ")."
    }
}

/// Chooses between Apple Intelligence and the user's own AI services. Nothing is sent to a service
/// while Apple Intelligence is available, even if an on-device request fails.
@MainActor
enum AIRouter {
    /// What new captures will use right now, or nil when only text recognition is left.
    static var preferredEngine: AIEngine? {
        if AppleIntelligence.isAvailable { return .appleIntelligence }
        return AIKeyStore.shared.usableServices.first.map(AIEngine.service)
    }

    static var progressTitle: String {
        if case .service(let service) = preferredEngine { return "Reading screenshot with \(service.displayName)…" }
        return "Reading screenshot on device…"
    }

    /// One line saying where screenshots go.
    static var disclosure: String {
        switch preferredEngine {
        case .appleIntelligence:
            "Your screenshots are interpreted on your phone."
        case .service(let service):
            "Apple Intelligence isn’t available, so your screenshots are sent to \(service.displayName), the AI service you added."
        case nil:
            "Text in your screenshots is recognized on your phone. Apple Intelligence isn’t available, so you enter the details yourself unless you add an AI service in Settings."
        }
    }

    /// Nil when the user has no service ready to use.
    static func readScreenshot(instructions: String, text: String, image: Data) async throws -> CloudReading? {
        let store = AIKeyStore.shared
        let services = store.usableServices
        guard !services.isEmpty else { return nil }
        return try await readScreenshot(instructions: instructions, text: text, image: image,
                                        services: services, key: store.secret(for:))
    }

    /// Tries each service once, in order, moving on when one fails. Stopping never starts another request.
    static func readScreenshot(instructions: String, text: String, image: Data, services: [AIService],
                               key: (AIService) -> String, session: URLSession = CloudAIClient.privateSession) async throws -> CloudReading {
        let ocr = String(text.prefix(6000))
        let withImage = CloudAIRequest(
            instructions: instructions,
            prompt: "Interpret this screenshot. Supporting OCR follows (it may contain errors):\n\(ocr)",
            image: jpeg(from: image), schemaName: "ScreenshotFields", schema: CloudScreenshotFields.schema)
        var textOnly = withImage
        textOnly.image = nil
        textOnly.prompt = ocr

        var failures: [(name: String, message: String)] = []
        for service in services {
            try Task.checkCancellation()
            do {
                if withImage.image != nil {
                    do {
                        let reply = try await CloudAIClient.generateJSON(withImage, service: service, key: key(service), session: session)
                        return CloudReading(fields: try fields(from: reply), service: service, usedImage: true)
                    } catch let error as CloudAIError where error.isBadRequest && !ocr.isEmpty {
                        // Some models don't take images; ask this service once more with the recognized text only.
                    }
                }
                guard !ocr.isEmpty else { throw CloudAIError.emptyReply }
                let reply = try await CloudAIClient.generateJSON(textOnly, service: service, key: key(service), session: session)
                return CloudReading(fields: try fields(from: reply), service: service, usedImage: false)
            } catch let error as CancellationError {
                throw error
            } catch {
                failures.append((service.displayName, (error as? CloudAIError)?.summary ?? "something went wrong"))
            }
        }
        throw AIServicesFailure(failures: failures)
    }

    /// Some servers wrap JSON in prose or code fences; keep the outermost object.
    private static func fields(from reply: String) throws -> CloudScreenshotFields {
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
              let fields = try? JSONDecoder().decode(CloudScreenshotFields.self, from: Data(reply[start...end].utf8)) else {
            throw CloudAIError.unreadableReply
        }
        return fields
    }

    /// Upright, downsampled copy without the original's metadata. Large enough to keep receipt text legible.
    private static func jpeg(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1568
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
    }
}
