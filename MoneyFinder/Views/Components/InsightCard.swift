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
        VStack(alignment: .leading, spacing: 16) {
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

            VStack(alignment: .leading, spacing: 4) {
                Text("Total spent")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(amount)
                    .font(.title.bold().monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)

                Text(entryCount == 1 ? "1 entry" : "\(entryCount) entries")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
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
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .accessibilityLabel(accessibilityLabel)
    }
}
