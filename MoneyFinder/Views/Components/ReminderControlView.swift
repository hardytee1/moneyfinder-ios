import SwiftUI
import UIKit

struct ReminderControlView: View {
    @Environment(ReminderManager.self) private var reminderManager
    @Environment(\.openURL) private var openURL
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: reminderBinding) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Daily reminder")
                        .font(.body.weight(.medium))
                    Text("Every day at \(timeLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("dailyReminderToggle")
            .disabled(isWorking || reminderManager.authorizationState == .denied)

            if isWorking {
                ProgressView("Updating reminder…")
                    .font(.caption)
            }

            if reminderManager.authorizationState == .denied {
                Text("Notifications are off for MoneyFinder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open iOS Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
                .font(.caption.weight(.semibold))
            }

            if let error = reminderManager.lastErrorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 3)
        .task { await reminderManager.refreshAuthorizationStatus() }
    }

    private var reminderBinding: Binding<Bool> {
        Binding(
            get: { reminderManager.isEnabled },
            set: { shouldEnable in
                if shouldEnable {
                    Task {
                        isWorking = true
                        _ = await reminderManager.enable()
                        isWorking = false
                    }
                } else {
                    reminderManager.disable()
                }
            }
        )
    }

    private var timeLabel: String {
        var components = Calendar.autoupdatingCurrent.dateComponents(
            [.year, .month, .day],
            from: .now
        )
        components.hour = ReminderSchedule.hour
        components.minute = ReminderSchedule.minute
        guard let date = Calendar.autoupdatingCurrent.date(from: components) else {
            return "8:00 PM"
        }
        return date.formatted(date: .omitted, time: .shortened)
    }
}
