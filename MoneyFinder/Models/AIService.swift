import SwiftUI

/// A cloud AI provider the user can add for iPhones without Apple Intelligence.
enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case anthropic, openAI, gemini, openAICompatible

    var id: String { rawValue }

    var name: String {
        switch self {
        case .anthropic: "Claude"
        case .openAI: "OpenAI"
        case .gemini: "Gemini"
        case .openAICompatible: "Custom Server"
        }
    }

    var fullName: String {
        switch self {
        case .anthropic: "Claude (Anthropic)"
        case .openAI: "OpenAI"
        case .gemini: "Gemini (Google)"
        case .openAICompatible: "OpenAI-Compatible Server"
        }
    }

    /// Suggested model. Providers retire models, so "Check Key" offers the ones the key can use now.
    var defaultModel: String {
        switch self {
        case .anthropic: "claude-opus-5-5"
        case .openAI: "gpt-6.1-terra"
        case .gemini: "gemini-3.8-flash"
        case .openAICompatible: ""
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .anthropic: "https://api.anthropic.com/v1"
        case .openAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta"
        case .openAICompatible: ""
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .anthropic: "sk-ant-…"
        case .openAI: "sk-…"
        case .gemini: "AIza…"
        case .openAICompatible: "Optional"
        }
    }

    /// Local servers such as LM Studio or Ollama often run without a key.
    var requiresKey: Bool { self != .openAICompatible }

    var tint: Color {
        switch self {
        case .anthropic: .orange
        case .openAI: .green
        case .gemini: .blue
        case .openAICompatible: .gray
        }
    }

    var monogram: String {
        switch self {
        case .anthropic: "C"
        case .openAI: "O"
        case .gemini: "G"
        case .openAICompatible: "S"
        }
    }
}

/// One AI service the user added. Its API key lives in the Keychain, never here.
struct AIService: Codable, Identifiable, Hashable {
    var id = UUID()
    var provider: AIProvider
    var nickname = ""
    var model: String
    /// Blank uses the provider's own address.
    var baseURL = ""
    var isEnabled = true
    /// Last characters of the key, shown so the user can tell keys apart.
    var keyHint = ""

    init(provider: AIProvider) {
        self.provider = provider
        model = provider.defaultModel
    }

    var displayName: String { nickname.trimmed.isEmpty ? provider.name : nickname.trimmed }

    var resolvedBaseURL: String {
        var url = baseURL.trimmed.isEmpty ? provider.defaultBaseURL : baseURL.trimmed
        while url.hasSuffix("/") { url.removeLast() }
        return url
    }

    /// "localhost:1234" parses as a URL whose scheme is "localhost", so check for a web scheme and a host.
    var hasValidAddress: Bool {
        guard let url = URL(string: resolvedBaseURL) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && !(url.host() ?? "").isEmpty
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
