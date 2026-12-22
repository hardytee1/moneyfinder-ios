import Charts
import SwiftData
import SwiftUI

/// Spending and income by week, month or year, one currency at a time.
struct StatisticsView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var expenses: [Expense]
    @State private var period: InsightPeriod = .month
    /// Nil follows the current period.
    @State private var anchor: Date?
    @State private var chosenCurrency: CurrencyProfile?
    @State private var selectedBucket: String?

    private let calendar = SpendingDate.periodCalendar()

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            content(today: SpendingDate.canonicalDate(from: timeline.date))
        }
    }

    private var currencies: [CurrencyProfile] {
        CurrencySpendingTotals.summarize(expenses.filter { $0.kind != .transfer }).map(\.profile)
    }

    /// The app's own currency if it's in use, otherwise the first one that is.
    private var currency: CurrencyProfile {
        if let chosenCurrency, currencies.contains(chosenCurrency) { return chosenCurrency }
        let preferred = AppCurrency.current()
        return currencies.contains(preferred) ? preferred : currencies.first ?? preferred
    }

    private func money(_ minorUnits: Int64) -> String {
        CurrencyAmount.formatted(minorUnits: minorUnits, profile: currency)
    }

    private func content(today: Date) -> some View {
        let interval = PeriodSpendingCalculator.interval(for: period, containing: anchor ?? today, calendar: calendar)
        let current = PeriodSpendingCalculator.interval(for: period, containing: today, calendar: calendar)
        let statistics = StatisticsCalculator.statistics(
            expenses, profile: currency, period: period, interval: interval, calendar: calendar)
        return List {
            Section {
                Picker("Period", selection: $period) {
                    ForEach(InsightPeriod.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("statisticsPeriod")
                PeriodNavigator(
                    period: period, title: SpendingDate.periodTitle(for: period, interval: interval),
                    isCurrent: interval.start >= current.start
                ) { offset in
                    anchor = PeriodNavigator.anchor(
                        moving: offset, from: interval, period: period, today: today, calendar: calendar)
                    selectedBucket = nil
                }
                if currencies.count > 1 {
                    Picker("Currency", selection: Binding(get: { currency }, set: { chosenCurrency = $0 })) {
                        ForEach(currencies, id: \.self) { Text($0.code).tag($0) }
                    }
                    .accessibilityIdentifier("statisticsCurrency")
                }
            }
            Section { totals(statistics) }
            if statistics.spentMinorUnits > 0 {
                Section("Spending over time") { trend(statistics) }
                Section("Spending by category") {
                    ForEach(statistics.categories) { share in
                        CategoryShareRow(share: share, amount: money(share.minorUnits))
                    }
                }
            } else {
                ContentUnavailableView(
                    "No Spending", systemImage: "chart.bar",
                    description: Text("There are no payments in this \(period.title.lowercased())."))
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Statistics")
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .large)
        .onChange(of: period) {
            anchor = nil
            selectedBucket = nil
        }
    }

    @ViewBuilder
    private func totals(_ statistics: PeriodStatistics) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Total spent").font(.subheadline).foregroundStyle(.secondary)
            Text(money(statistics.spentMinorUnits)).font(.title.bold())
            if let change = statistics.changeFromPrevious {
                let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
                Label(
                    change == 0 ? "Same as the previous \(period.title.lowercased())"
                        : "\(percent) \(change > 0 ? "more" : "less") than the previous \(period.title.lowercased())",
                    systemImage: change == 0 ? "equal" : change > 0 ? "arrow.up" : "arrow.down")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("statisticsSpent")
        LabeledContent("Income", value: money(statistics.incomeMinorUnits))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("statisticsIncome")
        LabeledContent("Income minus spending", value: money(statistics.netMinorUnits))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("statisticsNet")
    }

    // MARK: Trend

    private func trend(_ statistics: PeriodStatistics) -> some View {
        let buckets = statistics.buckets
        let selected = buckets.first { $0.id == selectedBucket }
        let peak = buckets.max { $0.minorUnits < $1.minorUnits }
        return VStack(alignment: .leading, spacing: 8) {
            if let bucket = selected ?? peak {
                Text("\(selected == nil ? "Highest: " : "")\(label(bucket)), \(money(bucket.minorUnits))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trendReadout")
            }
            Chart(buckets) { bucket in
                BarMark(
                    // One slot per day or month, so each label is centered under its own bar.
                    x: .value("Date", bucket.id),
                    y: .value("Spent", majorUnits(bucket.minorUnits)),
                    width: .ratio(period == .month ? 0.7 : 0.5)
                )
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                .foregroundStyle(Color.accentColor.opacity(selected == nil || selected?.id == bucket.id ? 1 : 0.35))
                .accessibilityLabel(label(bucket))
                .accessibilityValue(money(bucket.minorUnits))
            }
            .chartXScale(domain: buckets.map(\.id))
            .chartXSelection(value: $selectedBucket)
            // The default gesture needs a press and hold inside a list, and forgets the bar afterwards.
            .chartGesture { chart in
                SpatialTapGesture().onEnded { chart.selectXValue(at: $0.location.x) }
            }
            .chartXAxis {
                // A category axis makes a mark for every slot, whatever values it's given.
                AxisMarks { value in
                    AxisValueLabel {
                        if value.index.isMultiple(of: labelStep),
                           let bucket = buckets.first(where: { $0.id == value.as(String.self) }) {
                            Text(axisLabel(bucket.interval.start)).fixedSize()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(amount.formatted(.number.notation(.compactName)))
                        }
                    }
                }
            }
            .frame(height: 200)
        }
        .padding(.vertical, 4)
    }

    private func majorUnits(_ minorUnits: Int64) -> Double {
        Double(minorUnits) / pow(10, Double(currency.fractionDigits))
    }

    /// Weekly labels in a month, every other month in a year, every day in a week.
    private var labelStep: Int {
        switch period {
        case .week: 1
        case .month: 7
        case .year: 2
        }
    }

    private func dateText(_ date: Date, _ template: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = SpendingDate.storageTimeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    private func axisLabel(_ date: Date) -> String {
        switch period {
        case .week: dateText(date, "EEE")
        case .month: dateText(date, "d")
        case .year: dateText(date, "MMM")
        }
    }

    private func label(_ bucket: SpendingBucket) -> String {
        dateText(bucket.interval.start, period == .year ? "MMMM yyyy" : "EEE d MMM")
    }
}

/// Every bar has the same hue: length carries the amount, the icon and name say which category.
private struct CategoryShareRow: View {
    let share: CategorySpending
    let amount: String
    @Environment(\.ledgerDirectory) private var directory

    var body: some View {
        let category = directory.categories.info(for: share.categoryRawValue)
        HStack(spacing: 12) {
            LedgerIcon(symbolName: category.symbolName, color: category.color)
            VStack(alignment: .leading, spacing: 6) {
                AmountRow(amount: amount, font: .body) { Text(category.title) }
                HStack(spacing: 8) {
                    GeometryReader { geometry in
                        UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                            .fill(Color.accentColor)
                            .frame(width: max(geometry.size.width * share.share, 2))
                    }
                    .frame(height: 8)
                    Text(share.share.formatted(.percent.precision(.fractionLength(0))))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
