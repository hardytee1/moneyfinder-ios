import SwiftUI

struct InsightCard: View {
    @Binding var selectedPeriod: InsightPeriod
    let periodTitle: String
    let amount: String
    let entryCount: Int
    let isCurrentPeriod: Bool
    let movePrevious: () -> Void
    let moveNext: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Picker("Insight period", selection: $selectedPeriod) {
                ForEach(InsightPeriod.allCases) { period in
                    Text(period.title).tag(period)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                periodButton(
                    systemImage: "chevron.left",
                    accessibilityLabel: "Previous \(selectedPeriod.title.lowercased())",
                    action: movePrevious
                )

                Text(periodTitle)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                periodButton(
                    systemImage: "chevron.right",
                    accessibilityLabel: "Next \(selectedPeriod.title.lowercased())",
                    disabled: isCurrentPeriod,
                    action: moveNext
                )
            }

            VStack(spacing: 5) {
                Text("SPENT")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.8)

                Text(amount)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)

                Text(entryCount == 1 ? "1 entry" : "\(entryCount) entries")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.05), radius: 14, y: 5)
        }
    }

    private func periodButton(
        systemImage: String,
        accessibilityLabel: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 44, height: 44)
                .background(Color(.tertiarySystemGroupedBackground), in: Circle())
        }
        .disabled(disabled)
        .accessibilityLabel(accessibilityLabel)
    }
}
