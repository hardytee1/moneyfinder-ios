import SwiftUI

/// Decorative. The category or account name always appears beside it.
struct LedgerIcon: View {
    let symbolName: String
    let color: LedgerColor
    @ScaledMetric(relativeTo: .body) private var scaledSize: CGFloat = 34

    var body: some View {
        // Text needs the room more than a decoration does at the largest sizes.
        let size = min(scaledSize, 48)
        Image(systemName: symbolName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color.color)
            .frame(width: size, height: size)
            .background(color.color.opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }
}

/// Text with an amount beside it, or below it at accessibility text sizes. The amount never breaks mid-number.
struct AmountRow<Leading: View>: View {
    let amount: String
    var font: Font = .body.weight(.semibold)
    var style: AnyShapeStyle = AnyShapeStyle(.primary)
    @ViewBuilder let leading: Leading
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            leading
            if !isLarge { Spacer(minLength: 0) }
            Text(amount)
                .font(font.monospacedDigit())
                .foregroundStyle(style)
                // Shrinking is only for the stacked layout; beside text it made neighboring rows differ in size.
                .lineLimit(isLarge ? 1 : nil)
                .minimumScaleFactor(isLarge ? 0.5 : 1)
                .layoutPriority(1)
        }
    }
}

struct CategoryPicker: View {
    let kind: TransactionKind
    @Binding var selection: String
    @Environment(\.ledgerDirectory) private var directory

    var body: some View {
        Picker("Category", selection: $selection) {
            ForEach(directory.categories.choices(for: kind, current: selection)) {
                Label($0.title, systemImage: $0.symbolName).tag($0.id)
            }
        }
        // With icons in the menu, VoiceOver would otherwise read only "Category".
        .accessibilityValue(directory.categories.info(for: selection).title)
        .accessibilityIdentifier("expenseCategory")
        .onChange(of: kind) { _, kind in
            // A spending category makes no sense for income, and the other way round.
            if !directory.categories.choices(for: kind).contains(where: { $0.id == selection }) {
                selection = "uncategorized"
            }
        }
    }
}

struct AccountPicker: View {
    let title: String
    let accounts: [Account]
    var allowsNone = true
    @Binding var selection: UUID?

    var body: some View {
        Picker(title, selection: $selection) {
            if allowsNone || selection == nil { Text(allowsNone ? "No account" : "Choose").tag(UUID?.none) }
            ForEach(accounts) { account in
                Label(account.name, systemImage: account.type.symbolName).tag(UUID?.some(account.id))
            }
        }
        .accessibilityValue(accounts.first { $0.id == selection }?.name ?? (allowsNone ? "No account" : "Not chosen"))
    }
}
