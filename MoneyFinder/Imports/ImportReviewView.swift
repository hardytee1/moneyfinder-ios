import SwiftData
import SwiftUI

struct ImportReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var expenses: [Expense]
    @Query private var accounts: [Account]
    @State var draft: ImportDraft
    private enum Field: Hashable { case amount, merchant }
    @FocusState private var focusedField: Field?
    @State private var processing = false
    @State private var progressTitle = ""
    @State private var extraction: Task<ImportDraft, Error>?
    @State private var saving = false
    @State private var error: String?
    @State private var duplicateAcknowledged = false
    @State private var confirmsDiscard = false
    @State private var autoSavedExpense: Expense?
    @State private var showsAdded = false
    @State private var showsEditor = false

    private var profile: CurrencyProfile? { ImportValidation.profile(draft.currencyCode) }
    private var amount: Int64? {
        guard let profile else { return nil }
        return try? CurrencyAmount.parseMinorUnits(draft.amount, profile: profile)
    }
    private var alreadySaved: Bool { expenses.contains { $0.importFingerprint == draft.fingerprint } }
    private var similar: Bool {
        guard let amount, let date = draft.date else { return false }
        return expenses.contains {
            $0.amountMinorUnits == amount && $0.currencyCode == draft.currencyCode
                && Calendar.current.isDate($0.occurredAt, inSameDayAs: date)
        }
    }
    private var autoSaveEligible: Bool { ImportExpenseCommit.automaticallyEligible(draft) && !alreadySaved && !similar }
    /// The draft's time on its own day, for the picker. Only the hour and minute are kept.
    private var timeSelection: Binding<Date> {
        Binding(get: { SpendingDate.pickerDate(from: draft.date ?? SpendingDate.canonicalDate(from: draft.createdAt), minuteOfDay: draft.minuteOfDay) },
                set: { draft.minuteOfDay = SpendingDate.minuteOfDay(from: $0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                if let data = draft.imageData {
                    ImportScreenshotSection(data: data, edit: $draft.imageEdit,
                                            canEdit: !processing && !saving && !alreadySaved,
                                            canOpen: !processing && !saving)
                }
                Section {
                    if processing {
                        ProgressView(progressTitle)
                        // A service can take up to a minute on a poor connection, and Close waits for it.
                        if extraction != nil {
                            Button("Stop reading") { extraction?.cancel() }.accessibilityIdentifier("stopExtraction")
                        }
                    }
                    Text(draft.message)
                        .accessibilityIdentifier("extractionStatus")
                        .accessibilityValue(processing ? "processing" : "ready")
                    Button("Retry extraction") { Task { await extract() } }
                        .accessibilityIdentifier("retryExtraction")
                        .disabled(processing || saving || alreadySaved)
                    if alreadySaved { Text("This screenshot has already been saved. Close this draft to remove its temporary image.").foregroundStyle(.orange) }
                }
                Section("Review expense") {
                    TextField("Amount", text: $draft.amount).keyboardType(.decimalPad).accessibilityIdentifier("importAmount").focused($focusedField, equals: .amount)
                    Picker("Currency", selection: $draft.currencyCode) {
                        Text("Choose currency").tag("")
                        ForEach(ImportValidation.codes, id: \.self) { Text($0).tag($0) }
                    }
                    .accessibilityIdentifier("importCurrency")
                    TextField("Merchant (optional)", text: $draft.merchant).accessibilityIdentifier("importMerchant").focused($focusedField, equals: .merchant).submitLabel(.done).onSubmit { focusedField = nil }
                    if draft.date == nil {
                        Button("Choose transaction date") {
                            draft.date = SpendingDate.canonicalDate(from: .now)
                            draft.fillCaptureTimeIfNeeded()
                        }.accessibilityIdentifier("chooseImportDate")
                        Text("No unambiguous transaction date found. Choose the date shown in the screenshot.").font(.caption)
                    } else {
                        DatePicker("Transaction date", selection: Binding(get: { SpendingDate.pickerDate(from: draft.date ?? .now) }, set: { draft.date = SpendingDate.canonicalDate(from: $0) }), in: ...SpendingDate.endOfToday(), displayedComponents: .date)
                    }
                    if draft.minuteOfDay == nil {
                        Button("Add Time", systemImage: "clock") { draft.minuteOfDay = SpendingDate.minuteOfDay(from: draft.createdAt) }
                            .accessibilityIdentifier("addImportTime")
                    } else {
                        HStack {
                            DatePicker("Time", selection: timeSelection, displayedComponents: .hourAndMinute)
                                .accessibilityIdentifier("importTime")
                            Button("Remove Time", systemImage: "xmark.circle.fill") { draft.minuteOfDay = nil }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("removeImportTime")
                        }
                    }
                    Picker("Category", selection: $draft.category) {
                        ForEach(ExpenseCategory.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .accessibilityIdentifier("importCategory")
                    if let profile, accounts.contains(where: { !$0.isArchived && $0.profile == profile }) {
                        Picker("Account", selection: Binding(
                            get: { ImportExpenseCommit.account(for: draft, in: accounts)?.id },
                            set: { draft.accountID = $0; draft.accountChosen = true }
                        )) {
                            Text("No account").tag(UUID?.none)
                            ForEach(AccountLedger.active(accounts).filter { $0.profile == profile }) {
                                Text($0.name).tag(UUID?.some($0.id))
                            }
                        }
                        .accessibilityIdentifier("importAccount")
                    }
                    Text("Category is optional. You can change it later.").font(.caption)
                }.disabled(processing || saving || alreadySaved)
                if similar && !alreadySaved {
                    Section {
                        Text("An expense with the same date, amount, and currency already exists. Check before saving another.")
                        Toggle("Save as a separate expense", isOn: $duplicateAcknowledged)
                    }
                }
                if !draft.recognizedText.isEmpty {
                    Section { DisclosureGroup("Recognized text") { Text(draft.recognizedText).textSelection(.enabled).accessibilityIdentifier("ocrText") }.accessibilityIdentifier("recognizedText") }
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                Section { Button("Discard Import", role: .destructive) { confirmsDiscard = true }.disabled(processing || saving) }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Review Import")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }.accessibilityIdentifier("importKeyboardDone")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { Task { await close() } }.accessibilityIdentifier("closeImport").disabled(processing || saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.accessibilityIdentifier("saveImport")
                        .disabled(processing || saving || alreadySaved || amount == nil || draft.date == nil || (similar && !duplicateAcknowledged))
                }
            }
            .interactiveDismissDisabled()
            .alert("Added to Transactions", isPresented: $showsAdded) {
                Button("Undo", role: .destructive) { Task { await undoAutomaticSave() } }
                Button("Edit") { showsEditor = true }
                Button("Done", role: .cancel) { dismiss() }
            } message: {
                if let expense = autoSavedExpense {
                    Text("\(CurrencyAmount.formatted(minorUnits: expense.amountMinorUnits, profile: .init(code: expense.currencyCode, fractionDigits: expense.currencyFractionDigits))) was saved automatically. You can edit or undo this entry.")
                }
            }
            .sheet(isPresented: $showsEditor, onDismiss: { dismiss() }) { if let expense = autoSavedExpense { ExpenseEditorView(request: .init(expense: expense)) } }
            .confirmationDialog("Discard this screenshot and draft?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) {
                    Task {
                        do { try await ImportStore.shared.remove(draft.id); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
            .task {
                if draft.imageData == nil {
                    do { draft.imageData = try await ImportStore.shared.image(draft.id) }
                    catch { self.error = error.localizedDescription }
                }
                guard !draft.processed else { return }
                await extract()
                await autoSaveIfEnabled()
            }
        }
        .holdsIncomingCaptures()
    }

    @MainActor
    private func extract() async {
        guard !processing, !saving else { return }
        error = nil
        progressTitle = AIRouter.progressTitle
        processing = true
        defer { processing = false; extraction = nil }
        do {
            if draft.imageData == nil { draft.imageData = try await ImportStore.shared.image(draft.id) }
            let current = draft
            if case .service = AIRouter.preferredEngine {
                let reading = Task { try await ScreenshotExtraction.extract(current) }
                extraction = reading
                draft = try await withTaskCancellationHandler { try await reading.value } onCancel: { reading.cancel() }
            } else {
                draft = try await ScreenshotExtraction.extract(current)
            }
            try await ImportStore.shared.save(draft)
        } catch {
            self.error = "Couldn’t read this screenshot. Your entries are preserved. \(error.localizedDescription)"
        }
    }

    private func close() async {
        do {
            if alreadySaved { try await ImportStore.shared.remove(draft.id) }
            else { try await ImportStore.shared.save(draft) }
            dismiss()
        } catch { self.error = "Couldn’t keep the draft. \(error.localizedDescription)" }
    }

    private func save() async {
        guard !saving, !alreadySaved, profile != nil, amount != nil, draft.date != nil,
              !similar || duplicateAcknowledged else { return }
        saving = true
        defer { saving = false }
        // The commit keeps the screenshot with the expense; without it the commit explains what to do.
        if draft.imageData == nil { draft.imageData = try? await ImportStore.shared.image(draft.id) }
        do { try ImportExpenseCommit.save(draft, in: context, allowSimilar: duplicateAcknowledged) }
        catch { self.error = error.localizedDescription; return }
        do { try await ImportStore.shared.remove(draft.id); dismiss() }
        catch { self.error = "Expense saved. Close this draft to retry temporary image cleanup." }
    }

    private func autoSaveIfEnabled() async {
        guard CapturePreferences.defaults.bool(forKey: CapturePreferences.autoSaveKey), error == nil, autoSaveEligible else { return }
        saving = true
        defer { saving = false }
        let candidate = draft
        draft.automaticSaveAttempted = true
        do {
            // Persist the attempt before committing: an interruption returns this capture to manual review.
            try await ImportStore.shared.save(draft)
            autoSavedExpense = try ImportExpenseCommit.save(candidate, in: context, allowSimilar: false, automatic: true)
            do {
                try await ImportStore.shared.remove(draft.id)
            } catch {
                self.error = "Added to Transactions. The temporary capture is still awaiting cleanup."
            }
            showsAdded = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func undoAutomaticSave() async {
        guard let expense = autoSavedExpense else { return }
        context.delete(expense)
        do {
            try context.save()
            autoSavedExpense = nil
            draft.message = "Automatic save undone. Review this capture before saving it again."
            do { try await ImportStore.shared.save(draft) }
            catch { self.error = "The entry was undone, but the capture draft could not be restored: \(error.localizedDescription)" }
            showsAdded = false
        } catch {
            context.rollback()
            self.error = "The saved entry could not be undone. It remains in Transactions."
        }
    }
}

/// The screenshot under review. Rotating and cropping change only the image kept with the transaction:
/// extraction and duplicate checks always use the screenshot as it arrived.
private struct ImportScreenshotSection: View {
    let data: Data
    @Binding var edit: ImageEdit
    /// Off while extraction or a save could overwrite the draft, and once the screenshot is saved.
    let canEdit: Bool
    /// Off while extraction runs, so an automatic save's confirmation never lands under the viewer.
    let canOpen: Bool
    @State private var preview: UIImage?
    @State private var viewer: ViewerRequest?

    private struct ViewerRequest: Identifiable {
        let id = UUID()
        let startsCropping: Bool
    }

    var body: some View {
        Section {
            Button { viewer = ViewerRequest(startsCropping: false) } label: {
                Group {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit()
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 260)
            }
            .buttonStyle(.plain)
            .disabled(!canOpen)
            .accessibilityLabel("Imported screenshot")
            .accessibilityValue(preview?.shapeDescription ?? "")
            .accessibilityHint(canEdit ? "Opens the screenshot to zoom, rotate or crop it" : "Opens the screenshot to zoom")
            .accessibilityIdentifier("importImage")
            // On this row, not the section: a list applies a section's modifiers to every row in it.
            .task(id: ImageRendering(data: data, edit: edit)) {
                if let rendered = await AttachmentImage.renderedImage(data, edit: edit, maxPixelSize: 1200) { preview = rendered }
            }
            .sheet(item: $viewer) { request in
                ImageViewer(source: data, edit: $edit, tools: canEdit ? .immediate : .none, startsCropping: request.startsCropping)
            }
            HStack {
                Button("Rotate Left", systemImage: "rotate.left") { edit.rotateLeft() }
                    .accessibilityIdentifier("rotateImportImage")
                Spacer()
                Button("Crop", systemImage: "crop") { viewer = ViewerRequest(startsCropping: true) }
                    .accessibilityIdentifier("cropImportImage")
                if !edit.isIdentity {
                    Spacer()
                    Button("Reset") { edit = ImageEdit() }
                        .accessibilityIdentifier("resetImportImage")
                }
            }
            .buttonStyle(.borderless)
            .disabled(!canEdit)
        } footer: {
            Text("Rotating and cropping change only the image saved with the transaction. The details are read from the whole screenshot.")
        }
    }
}
