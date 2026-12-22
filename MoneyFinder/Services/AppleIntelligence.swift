import Foundation
import FoundationModels

/// Availability of Apple's on-device language model, on every iOS version the app supports.
enum AppleIntelligence {
    enum Status: Equatable {
        case available
        case systemTooOld
        case deviceNotEligible
        case notEnabled
        case modelNotReady
        case unavailable

        var title: String {
            switch self {
            case .available: "Available"
            case .systemTooOld: "Needs iOS 26 or later"
            case .deviceNotEligible: "Not supported on this iPhone"
            case .notEnabled: "Turned off"
            case .modelNotReady: "Downloading model"
            case .unavailable: "Unavailable"
            }
        }
    }

    static var status: Status {
#if DEBUG
        // Launch with `-SimulateNoAppleIntelligence YES` to exercise the AI services fallback.
        if CapturePreferences.defaults.bool(forKey: "SimulateNoAppleIntelligence") { return .deviceNotEligible }
#endif
        guard #available(iOS 26, *) else { return .systemTooOld }
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return .deviceNotEligible
            case .appleIntelligenceNotEnabled: return .notEnabled
            case .modelNotReady: return .modelNotReady
            @unknown default: return .unavailable
            }
        }
    }

    static var isAvailable: Bool { status == .available }
}
