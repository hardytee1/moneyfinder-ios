import Foundation
import SwiftData

/// A category the user made. Entries refer to it by `rawValue`, like the built-in ones.
@Model
final class CustomCategory {
    static let prefix = "custom."

    @Attribute(.unique) var id: UUID
    var name: String
    var symbolName: String
    var colorRawValue: String
    /// Removed categories are kept, so entries that already use them keep their name and icon.
    var isArchived: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = "tag",
        color: LedgerColor = .blue,
        isArchived: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorRawValue = color.rawValue
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    var rawValue: String { Self.prefix + id.uuidString }

    var color: LedgerColor {
        get { LedgerColor(rawValue: colorRawValue) ?? .gray }
        set { colorRawValue = newValue.rawValue }
    }

    static let symbolChoices = [
        "tag", "house", "car", "fuelpump", "airplane", "bed.double", "fork.knife", "cup.and.saucer",
        "cart", "bag", "tshirt", "gift", "heart", "cross.case", "dumbbell", "pawprint",
        "book", "graduationcap", "gamecontroller", "film", "music.note", "tv", "phone", "wifi",
        "bolt", "drop", "wrench.and.screwdriver", "briefcase", "person.2", "leaf", "star", "creditcard",
    ]
}
