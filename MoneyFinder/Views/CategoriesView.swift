import SwiftData
import SwiftUI

struct CategoriesView: View {
    @Query(sort: \CustomCategory.name) private var categories: [CustomCategory]
    @State private var editing: CustomCategory?
    @State private var showsNew = false

    var body: some View {
        List {
            Section("Your categories") {
                ForEach(categories.filter { !$0.isArchived }) { category in
                    Button { editing = category } label: {
                        CategoryLabel(info: .init(id: category.rawValue, title: category.name,
                                                  symbolName: category.symbolName, color: category.color))
                    }
                    .buttonStyle(.plain)
                }
                Button { showsNew = true } label: { Label("New Category", systemImage: "plus.circle") }
                    .accessibilityIdentifier("addCategory")
            }
            Section("Built-in spending") {
                ForEach(ExpenseCategory.allCases) { CategoryLabel(info: $0.info) }
            }
            Section("Built-in income") {
                ForEach(IncomeCategory.allCases) { CategoryLabel(info: $0.info) }
            }
        }
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsNew) { CategoryEditorView() }
        .sheet(item: $editing) { CategoryEditorView(category: $0) }
    }
}

struct CategoryLabel: View {
    let info: CategoryInfo

    var body: some View {
        HStack(spacing: 12) {
            LedgerIcon(symbolName: info.symbolName, color: info.color)
            Text(info.title)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct CategoryEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.ledgerDirectory) private var directory
    @State private var name: String
    @State private var symbolName: String
    @State private var color: LedgerColor
    @State private var confirmsRemoval = false
    @State private var saveFailed = false

    private let category: CustomCategory?
    private let onCreate: (String) -> Void

    /// `onCreate` receives the stored value of a new category, so a form can select it.
    init(category: CustomCategory? = nil, onCreate: @escaping (String) -> Void = { _ in }) {
        self.category = category
        self.onCreate = onCreate
        _name = State(initialValue: category?.name ?? "")
        _symbolName = State(initialValue: category?.symbolName ?? "tag")
        _color = State(initialValue: category?.color ?? .blue)
    }

    private var isDuplicate: Bool {
        TransactionKind.allCases.flatMap { directory.categories.choices(for: $0) }.contains {
            $0.id != category?.rawValue && $0.title.localizedCaseInsensitiveCompare(name.trimmed) == .orderedSame
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).accessibilityIdentifier("categoryName")
                    ColorChoicePicker(selection: $color)
                } footer: {
                    if isDuplicate { Text("You already have a category with this name.").foregroundStyle(.red) }
                }
                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: 8) {
                        ForEach(CustomCategory.symbolChoices, id: \.self) { symbol in
                            Button { symbolName = symbol } label: {
                                LedgerIcon(symbolName: symbol, color: symbol == symbolName ? color : .gray)
                                    .frame(width: 44, height: 44)
                                    .overlay {
                                        if symbol == symbolName { Circle().stroke(color.color, lineWidth: 2) }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                            .accessibilityAddTraits(symbol == symbolName ? .isSelected : [])
                        }
                    }
                }
                if category != nil {
                    Section {
                        Button("Remove Category", role: .destructive) { confirmsRemoval = true }
                    }
                }
            }
            .navigationTitle(category == nil ? "New Category" : "Edit Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmed.isEmpty || isDuplicate)
                        .accessibilityIdentifier("saveCategory")
                }
            }
            .confirmationDialog("Remove this category?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                Button("Remove Category", role: .destructive) {
                    category?.isArchived = true
                    commit { dismiss() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You can’t choose it for new transactions. Existing ones keep it.")
            }
            .alert("Couldn’t Save Category", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Nothing was changed. Please try again.")
            }
        }
        .holdsIncomingCaptures()
    }

    private func save() {
        let saved: CustomCategory
        if let category {
            saved = category
        } else {
            saved = CustomCategory(name: "")
            modelContext.insert(saved)
        }
        saved.name = name.trimmed
        saved.symbolName = symbolName
        saved.color = color
        commit {
            if category == nil { onCreate(saved.rawValue) }
            dismiss()
        }
    }

    private func commit(then finish: () -> Void) {
        do {
            try modelContext.save()
            finish()
        } catch {
            modelContext.rollback()
            saveFailed = true
        }
    }
}
