import SwiftUI

/// The user's API keys for cloud AI, tried in order when Apple Intelligence isn't available.
struct AIServicesView: View {
    private let store = AIKeyStore.shared
    @State private var editing: EditorTarget?

    private struct EditorTarget: Identifiable {
        var service: AIService
        var isNew: Bool
        var id: UUID { service.id }
    }

    var body: some View {
        let usable = Set(store.usableServices.map(\.id))
        List {
            Section("In Use Now") { currentEngineRow }

            Section {
                ForEach(store.services) { service in
                    Button {
                        editing = EditorTarget(service: service, isNew: false)
                    } label: {
                        AIServiceRow(service: service, isUsable: usable.contains(service.id))
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("aiServiceRow")
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(service) }
                        Button(service.isEnabled ? "Turn Off" : "Turn On", systemImage: service.isEnabled ? "pause.circle" : "play.circle") {
                            store.setEnabled(!service.isEnabled, for: service)
                        }
                        .tint(.indigo)
                    }
                }
                .onMove { store.move(from: $0, to: $1) }

                Button("Add AI Service", systemImage: "plus.circle.fill") {
                    editing = EditorTarget(service: AIService(provider: .anthropic), isNew: true)
                }
                .accessibilityIdentifier("addAIService")
            } header: {
                Text("Your Services")
            } footer: {
                Text("Used only when Apple Intelligence isn’t available, from the top of the list down. If one fails, the next is tried. Keys stay in this iPhone’s Keychain.")
            }

            Section("Privacy") {
                Text("When a service is used, the whole screenshot and its recognized text are sent to it under your account and its terms. Bank screenshots can show names, balances and account numbers. Nothing is sent while Apple Intelligence is available, or if you add no service.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("AI Services")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.services.count > 1 { EditButton() }
        }
        .sheet(item: $editing) { target in
            AIServiceEditorView(service: target.service, isNew: target.isNew)
        }
    }

    private var currentEngineRow: some View {
        let engine = AIRouter.preferredEngine
        let title: String
        let detail: String
        switch engine {
        case .appleIntelligence:
            title = "Apple Intelligence"
            detail = store.services.isEmpty ? "On this iPhone." : "On this iPhone. Your services are kept for when it isn’t available."
        case .service(let service):
            title = "\(service.displayName) · \(service.model)"
            detail = "Apple Intelligence: \(AppleIntelligence.status.title.lowercasedFirstLetter)."
        case nil:
            title = "Text recognition only"
            detail = "Apple Intelligence: \(AppleIntelligence.status.title.lowercasedFirstLetter). Add a service to fill in captures automatically."
        }
        return HStack(spacing: 12) {
            if case .service(let service) = engine {
                ProviderBadge(provider: service.provider)
            } else {
                Image(systemName: engine == nil ? "text.viewfinder" : "sparkles")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("currentAIEngine")
    }
}

private extension String {
    /// Keeps names such as "iOS" intact, unlike `lowercased()`.
    var lowercasedFirstLetter: String { prefix(1).lowercased() + dropFirst() }
}

private struct AIServiceRow: View {
    let service: AIService
    let isUsable: Bool

    var body: some View {
        HStack(spacing: 12) {
            ProviderBadge(provider: service.provider)
                .opacity(service.isEnabled ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.displayName).font(.headline)
                Text(service.model.isEmpty ? "No model chosen" : service.model)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if !service.isEnabled {
                    Text("Off").font(.subheadline).foregroundStyle(.secondary)
                } else if !isUsable {
                    Text("Needs setup").font(.subheadline).foregroundStyle(.orange)
                }
                if !service.keyHint.isEmpty {
                    Text("••••\(service.keyHint)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct ProviderBadge: View {
    let provider: AIProvider

    var body: some View {
        Group {
            if provider == .openAICompatible {
                Image(systemName: "server.rack").font(.system(size: 14, weight: .semibold))
            } else {
                Text(provider.monogram).font(.system(size: 16, weight: .bold, design: .rounded))
            }
        }
        .foregroundStyle(.white)
        .frame(width: 32, height: 32)
        .background(provider.tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct AIServiceEditorView: View {
    let isNew: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var service: AIService
    @State private var key: String
    @State private var models: [String] = []
    @State private var check: CheckState = .idle
    @State private var saveError: String?
    @State private var confirmsDeletion = false

    private enum CheckState: Equatable {
        case idle, checking, passed(Int), failed(String)
    }

    init(service: AIService, isNew: Bool) {
        self.isNew = isNew
        _service = State(initialValue: service)
        _key = State(initialValue: isNew ? "" : AIKeyStore.shared.secret(for: service))
    }

    private var hasRequiredKey: Bool { !service.provider.requiresKey || !key.trimmed.isEmpty }
    private var canSave: Bool { !service.model.trimmed.isEmpty && hasRequiredKey && service.hasValidAddress }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Provider", selection: $service.provider) {
                        ForEach(AIProvider.allCases) { Text($0.fullName).tag($0) }
                    }
                    .accessibilityIdentifier("aiServiceProvider")
                    TextField("Nickname (optional)", text: $service.nickname)
                }

                Section {
                    SecureField(service.provider.keyPlaceholder, text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("API key")
                        .accessibilityIdentifier("aiServiceKey")
                } header: {
                    Text("API Key")
                } footer: {
                    Text(keyHelp)
                }

                Section {
                    TextField(service.provider.defaultBaseURL.isEmpty ? "http://192.168.1.20:1234/v1" : service.provider.defaultBaseURL,
                              text: $service.baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Server address")
                        .accessibilityIdentifier("aiServiceServer")
                } header: {
                    Text("Server")
                } footer: {
                    Text(service.provider == .openAICompatible
                         ? "The full address of an OpenAI-compatible server, such as LM Studio, Ollama or OpenRouter, usually ending in /v1."
                         : "Leave blank to connect to \(service.provider.name) directly. Change it only to go through your own proxy.")
                }

                Section {
                    HStack {
                        TextField("Model ID", text: $service.model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("aiServiceModel")
                        if !models.isEmpty {
                            Menu {
                                ForEach(models, id: \.self) { model in
                                    Button(model) { service.model = model }
                                }
                            } label: {
                                Image(systemName: "chevron.up.chevron.down")
                                    .accessibilityLabel("Choose a model")
                            }
                        }
                    }
                    Button {
                        Task { await checkKey() }
                    } label: {
                        HStack {
                            Label(service.provider.requiresKey ? "Check Key and Load Models" : "Check Server and Load Models", systemImage: "checkmark.shield")
                            if check == .checking { Spacer(); ProgressView() }
                        }
                    }
                    .accessibilityIdentifier("checkAIService")
                    .disabled(check == .checking || !hasRequiredKey || !service.hasValidAddress)
                } header: {
                    Text("Model")
                } footer: {
                    checkFooter.accessibilityIdentifier("aiServiceCheckResult")
                }

                Section {
                    Toggle("Use This Service", isOn: $service.isEnabled)
                }

                if let saveError { Section { Text(saveError).foregroundStyle(.red) } }

                if !isNew {
                    Section {
                        Button("Delete Service", role: .destructive) { confirmsDeletion = true }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Add AI Service" : service.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: service.provider) { old, new in
                if service.model.trimmed.isEmpty || service.model == old.defaultModel { service.model = new.defaultModel }
                resetCheck()
            }
            // A key belongs to one provider and address, so an earlier check says nothing about a changed one.
            .onChange(of: key) { resetCheck() }
            .onChange(of: service.baseURL) { resetCheck() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("saveAIService")
                        .disabled(!canSave)
                }
            }
            .confirmationDialog("Delete this AI service?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                Button("Delete \(service.displayName)", role: .destructive) {
                    AIKeyStore.shared.delete(service)
                    dismiss()
                }
            } message: {
                Text("Its key is removed from this iPhone’s Keychain. The key stays active with \(service.provider.name) until you revoke it there.")
            }
        }
        .holdsIncomingCaptures()
    }

    private var keyHelp: String {
        switch service.provider {
        case .anthropic: "Create a key in the Claude Console. It’s stored in this iPhone’s Keychain."
        case .openAI: "Create a key on the OpenAI Platform. It’s stored in this iPhone’s Keychain."
        case .gemini: "Create a key in Google AI Studio. It’s stored in this iPhone’s Keychain."
        case .openAICompatible: "Leave empty if your server doesn’t need one."
        }
    }

    private var checkedTitle: String { key.trimmed.isEmpty ? "Connected" : "The key works" }

    @ViewBuilder
    private var checkFooter: some View {
        switch check {
        case .idle:
            Text("Checking confirms the service answers and lists the models you can use. No screenshot is sent.")
        case .checking:
            Text("Checking…")
        case .passed(let count):
            if !models.isEmpty, !models.contains(service.model.trimmed) {
                Text("\(checkedTitle), but \(service.model.trimmed.isEmpty ? "no model is chosen" : "“\(service.model)” isn’t in its list"). Choose one of its \(count == 1 ? "model" : "\(count) models").")
                    .foregroundStyle(.orange)
            } else {
                Text("\(checkedTitle). \(count) \(count == 1 ? "model" : "models") available.").foregroundStyle(.green)
            }
        case .failed(let message):
            Text(message.prefix(1).uppercased() + message.dropFirst()).foregroundStyle(.red)
        }
    }

    private func resetCheck() {
        models = []
        check = .idle
    }

    private func checkKey() async {
        let checked = service
        let checkedKey = key
        check = .checking
        let result: CheckState
        var ids: [String] = []
        do {
            ids = try await CloudAIClient.availableModels(service: checked, key: checkedKey.trimmed)
            result = .passed(ids.count)
        } catch {
            result = .failed(error.localizedDescription)
        }
        // Ignore an answer about settings the user has since changed.
        guard check == .checking, checked.provider == service.provider, checked.baseURL == service.baseURL, checkedKey == key else { return }
        models = ids
        if service.model.trimmed.isEmpty, let first = ids.first { service.model = first }
        check = result
    }

    private func save() {
        do {
            try AIKeyStore.shared.save(service, secret: key)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
