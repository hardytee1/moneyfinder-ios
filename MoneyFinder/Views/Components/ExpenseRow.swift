import SwiftUI

struct ExpenseRow: View {
    let expense: Expense
    @Environment(\.ledgerDirectory) private var directory

    private var category: CategoryInfo { directory.categories.info(for: expense.categoryRawValue) }

    private var title: String {
        guard expense.kind == .transfer else { return category.title }
        return "Transfer"
    }

    private var amount: String {
        let value = CurrencyAmount.formatted(minorUnits: expense.amountMinorUnits, profile: expense.profile)
        return switch expense.kind {
        case .payment: "−\(value)"
        case .income: "+\(value)"
        case .transfer: value
        }
    }

    private var dateTime: String {
        SpendingDate.formattedDateTime(expense.occurredAt, minuteOfDay: expense.minuteOfDay)
    }

    private var accountText: String? {
        let source = directory.accountName(expense.accountID)
        guard expense.kind == .transfer else { return source }
        return "\(source ?? "No account") → \(directory.accountName(expense.destinationAccountID) ?? "No account")"
    }

    private var details: String { [dateTime, accountText].compactMap { $0 }.joined(separator: " · ") }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if expense.kind == .transfer {
                LedgerIcon(symbolName: "arrow.left.arrow.right", color: .gray)
            } else {
                LedgerIcon(symbolName: category.symbolName, color: category.color)
            }
            AmountRow(
                amount: amount,
                style: expense.kind == .income ? AnyShapeStyle(.green) : AnyShapeStyle(.primary)
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                        if expense.attachment != nil {
                            Image(systemName: "paperclip").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(details).font(.caption).foregroundStyle(.secondary)
                    if !expense.note.isEmpty {
                        Text(expense.note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [title, amount, dateTime, accountText, expense.note.isEmpty ? nil : expense.note,
             expense.attachment == nil ? nil : "Has image"]
                .compactMap { $0 }.joined(separator: ", "))
    }
}
