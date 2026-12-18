import Foundation

/// A recoverable import, deliberately separate from the SwiftData expense ledger.
enum ImportSource: String, Codable, Equatable { case manual, capture }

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
    var source: ImportSource = .manual
    var extractionSucceeded = false
    var currencyInferred = true
    var automaticSaveAllowed = false
    var automaticSaveAttempted = false
    /// The model's normalized amount disagreed with the printed total. Never saved automatically.
    var amountNeedsReview = false
    /// The user's choice in review. Until they choose, saving uses the first account in the draft's currency.
    var accountID: UUID?
    var accountChosen = false

    enum CodingKeys: String, CodingKey { case id, createdAt, fingerprint, imageData, recognizedText, amount, currencyCode, merchant, date, category, message, processed, isPurchase, source, currencyInferred, extractionSucceeded, automaticSaveAllowed, automaticSaveAttempted, amountNeedsReview, accountID, accountChosen }
    init(fingerprint: String, imageData: Data? = nil) {
        self.fingerprint = fingerprint
        self.imageData = imageData
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        fingerprint = try c.decode(String.self, forKey: .fingerprint)
        imageData = try c.decodeIfPresent(Data.self, forKey: .imageData)
        recognizedText = try c.decodeIfPresent(String.self, forKey: .recognizedText) ?? ""
        amount = try c.decodeIfPresent(String.self, forKey: .amount) ?? ""
        currencyCode = try c.decodeIfPresent(String.self, forKey: .currencyCode) ?? ""
        merchant = try c.decodeIfPresent(String.self, forKey: .merchant) ?? ""
        date = try c.decodeIfPresent(Date.self, forKey: .date)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "uncategorized"
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? "Ready to extract text."
        processed = try c.decodeIfPresent(Bool.self, forKey: .processed) ?? false
        isPurchase = try c.decodeIfPresent(Bool.self, forKey: .isPurchase) ?? false
        source = try c.decodeIfPresent(ImportSource.self, forKey: .source) ?? .manual
        currencyInferred = try c.decodeIfPresent(Bool.self, forKey: .currencyInferred) ?? true
        extractionSucceeded = try c.decodeIfPresent(Bool.self, forKey: .extractionSucceeded) ?? false
        automaticSaveAllowed = try c.decodeIfPresent(Bool.self, forKey: .automaticSaveAllowed) ?? false
        automaticSaveAttempted = try c.decodeIfPresent(Bool.self, forKey: .automaticSaveAttempted) ?? false
        // Legacy drafts can't be saved automatically anyway (automaticSaveAllowed defaults to false).
        amountNeedsReview = try c.decodeIfPresent(Bool.self, forKey: .amountNeedsReview) ?? false
        accountID = try c.decodeIfPresent(UUID.self, forKey: .accountID)
        accountChosen = try c.decodeIfPresent(Bool.self, forKey: .accountChosen) ?? false
    }
}
