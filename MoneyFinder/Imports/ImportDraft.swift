import Foundation

/// A recoverable import, deliberately separate from the SwiftData expense ledger.
struct ImportDraft: Codable, Identifiable {
    var id = UUID()
    var createdAt = Date()
    var fingerprint: String
    var imageData: Data?
    var recognizedText = ""
    var amount = ""
    var currencyCode = ""
    var merchant = ""
    var date: Date?
    var category = "uncategorized"
    var message = "Ready to extract text."
    var processed = false
    var isPurchase = false
}
