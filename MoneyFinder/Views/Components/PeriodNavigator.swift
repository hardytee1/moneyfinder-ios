import SwiftUI

/// Steps through weeks, months or years.
struct PeriodNavigator: View {
    let period: InsightPeriod
    let title: String
    let isCurrent: Bool
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            button("chevron.left", "Previous \(period.title.lowercased())") { move(-1) }
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("periodTitle")
            button("chevron.right", "Next \(period.title.lowercased())") { move(1) }
                .disabled(isCurrent)
        }
        .listRowSeparator(.hidden)
    }

    private func button(_ symbolName: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbolName).frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    /// The anchor after moving. Nil means the current period, which keeps following today.
    static func anchor(
        moving offset: Int, from interval: DateInterval, period: InsightPeriod, today: Date, calendar: Calendar
    ) -> Date? {
        guard let target = PeriodSpendingCalculator.shiftedAnchor(
            from: interval, period: period, by: offset, calendar: calendar) else { return nil }
        let current = PeriodSpendingCalculator.interval(for: period, containing: today, calendar: calendar)
        return target >= current.start ? nil : target
    }
}
