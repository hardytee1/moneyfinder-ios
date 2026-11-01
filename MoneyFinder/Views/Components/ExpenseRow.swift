import SwiftUI

struct ExpenseRow: View {
    let expense: Expense
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var profile: CurrencyProfile {
        CurrencyProfile(
            code: expense.currencyCode,
            fractionDigits: expense.currencyFractionDigits
        )
    }

    private var formattedAmount: String {
        CurrencyAmount.formatted(minorUnits: expense.amountMinorUnits, profile: profile)
    }

    private var formattedDate: String {
        SpendingDate.formattedDate(expense.occurredAt)
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(formattedDate) · \(ExpenseCategory(rawValue: expense.categoryRawValue)?.title ?? expense.categoryRawValue)")
                        .foregroundStyle(.secondary)
                    Text(formattedAmount)
                        .fontWeight(.semibold)
                }
            } else {
                HStack(spacing: 12) {
                    Text("\(formattedDate) · \(ExpenseCategory(rawValue: expense.categoryRawValue)?.title ?? expense.categoryRawValue)")
                        .font(.body)
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 8)

                    Text(formattedAmount)
                        .font(.body.monospacedDigit().weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(formattedAmount), \(formattedDate), \(ExpenseCategory(rawValue: expense.categoryRawValue)?.title ?? expense.categoryRawValue)")
    }
}
