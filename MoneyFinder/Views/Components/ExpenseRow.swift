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
        expense.occurredAt.formatted(
            .dateTime.weekday(.abbreviated).month(.abbreviated).day().year()
        )
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text(formattedDate)
                        .foregroundStyle(.secondary)
                    Text(formattedAmount)
                        .fontWeight(.semibold)
                    Text("Edit")
                        .font(.caption)
                        .foregroundStyle(.teal)
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "fork.knife")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.teal)
                        .frame(width: 36, height: 36)
                        .background(.teal.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)

                    Text(formattedDate)
                        .font(.body)
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 8)

                    Text(formattedAmount)
                        .font(.body.monospacedDigit().weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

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
        .accessibilityLabel("\(formattedAmount), \(formattedDate)")
    }
}
