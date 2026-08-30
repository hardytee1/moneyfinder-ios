#if DEBUG
import Foundation
import SwiftData

enum DebugPreviewDataSeeder {
    @MainActor
    static func seedIfRequested(in context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedSampleData") else { return }

        var descriptor = FetchDescriptor<Expense>()
        descriptor.fetchLimit = 1
        guard (try? context.fetch(descriptor))?.isEmpty == true else { return }

        let calendar = Calendar.autoupdatingCurrent
        let now = Date.now
        let currency = AppCurrency.current()
        let scale = (0..<currency.fractionDigits).reduce(Int64(1)) { value, _ in value * 10 }
        let majorAmounts: [Int64] = currency.code == "IDR"
            ? [35_000, 18_000, 52_000, 24_000, 41_000, 16_000, 48_000, 27_000, 63_000]
            : [18, 7, 24, 11, 20, 6, 22, 14, 29]
        let daysAgo = [0, 1, 2, 4, 8, 13, 19, 28, 35]

        for (index, offset) in daysAgo.enumerated() {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else {
                continue
            }
            context.insert(
                Expense(
                    amountMinorUnits: majorAmounts[index] * scale,
                    currencyCode: currency.code,
                    currencyFractionDigits: currency.fractionDigits,
                    occurredAt: SpendingDate.canonicalDate(from: day, calendar: calendar)
                )
            )
        }

        try? context.save()
    }
}
#endif
