import Foundation
import Observation
import Security

/// The user's AI services, in the order they're tried. Settings are kept in the app's preferences;
/// the keys themselves are kept in this device's Keychain.
@MainActor
@Observable
final class AIKeyStore {
    static let shared = AIKeyStore()

    private static let defaultsKey = "aiServices"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keychain: Keychain
    private(set) var services: [AIService] = []

    init(defaults: UserDefaults = CapturePreferences.defaults, keychain: Keychain = .aiKeys) {
        self.defaults = defaults
        self.keychain = keychain
        if let data = defaults.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([AIService].self, from: data) {
            services = saved
        }
    }

    /// Enabled services that have everything they need to make a request, in priority order.
    var usableServices: [AIService] {
        services.filter { service in
            service.isEnabled && !service.model.trimmed.isEmpty && service.hasValidAddress
                && (!service.provider.requiresKey || !secret(for: service).isEmpty)
        }
    }

    func secret(for service: AIService) -> String {
        keychain.read(account: service.id.uuidString) ?? ""
    }

    /// Adds or updates a service. Nothing is saved when the Keychain rejects the key.
    func save(_ service: AIService, secret: String) throws {
        var service = service
        let key = secret.trimmed
        if key.isEmpty {
            keychain.delete(account: service.id.uuidString)
            service.keyHint = ""
        } else {
            try keychain.write(key, account: service.id.uuidString)
            service.keyHint = key.count >= 8 ? String(key.suffix(4)) : ""
        }
        if let index = services.firstIndex(where: { $0.id == service.id }) {
            services[index] = service
        } else {
            services.append(service)
        }
        persist()
    }

    func delete(_ service: AIService) {
        keychain.delete(account: service.id.uuidString)
        services.removeAll { $0.id == service.id }
        persist()
    }

    func move(from source: IndexSet, to destination: Int) {
        services.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func setEnabled(_ enabled: Bool, for service: AIService) {
        guard let index = services.firstIndex(where: { $0.id == service.id }) else { return }
        services[index].isEnabled = enabled
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(services) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}

/// Minimal generic-password Keychain access for API keys.
struct Keychain {
    var service: String

    static var aiKeys: Keychain {
#if DEBUG
        if let session = SimulatorTestSupport.session { return Keychain(service: "MoneyFinder.ai-keys.\(session)") }
#endif
        return Keychain(service: "MoneyFinder.ai-keys")
    }

    struct WriteError: LocalizedError {
        var status: OSStatus
        var errorDescription: String? {
            "Couldn’t store the key in this iPhone’s Keychain (error \(status)). Nothing was saved."
        }
    }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func write(_ value: String, account: String) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            // Stays on this iPhone: not synced, and not restored to another device from a backup.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(account).merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw WriteError(status: status) }
    }

    func read(account: String) -> String? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
