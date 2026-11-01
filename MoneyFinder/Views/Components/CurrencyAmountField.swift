import SwiftUI
import UIKit

/// A native text field that adds grouping without moving the insertion point.
struct CurrencyAmountField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let currency: CurrencyProfile
    var textStyle: UIFont.TextStyle = .body
    var alignment: NSTextAlignment = .natural
    let canSave: Bool
    let onSave: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.borderStyle = .none
        field.placeholder = "0"
        field.textColor = .label
        field.tintColor = UIColor(Color.accentColor)
        field.adjustsFontForContentSizeCategory = true
        field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartInsertDeleteType = .no
        field.keyboardType = currency.fractionDigits == 0 ? .numberPad : .decimalPad
        field.accessibilityLabel = "Amount in \(currency.code)"
        field.accessibilityIdentifier = "amountField"
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(
            context.coordinator, action: #selector(Coordinator.editingChanged(_:)),
            for: .editingChanged)
        field.inputAccessoryView = context.coordinator.toolbar
        context.coordinator.field = field
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        let preferredFont = UIFont.preferredFont(forTextStyle: textStyle)
        field.font = UIFont.monospacedDigitSystemFont(
            ofSize: preferredFont.pointSize, weight: .regular)
        field.textAlignment = alignment
        if field.text != text {
            field.undoManager?.removeAllActions(withTarget: context.coordinator)
            field.text = text
        }
        context.coordinator.saveButton.isEnabled = canSave
        if isFocused, !field.isFirstResponder, field.window != nil {
            field.becomeFirstResponder()
        } else if !isFocused, field.isFirstResponder {
            field.resignFirstResponder()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context)
        -> CGSize?
    {
        CGSize(width: proposal.width ?? 120, height: max(44, (uiView.font?.lineHeight ?? 22) + 8))
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: CurrencyAmountField
        weak var field: UITextField?

        lazy var saveButton: UIBarButtonItem = {
            let item = UIBarButtonItem(
                title: "Save", style: .done, target: self, action: #selector(save))
            item.accessibilityIdentifier = "keyboardSaveExpense"
            return item
        }()

        lazy var toolbar: UIToolbar = {
            let toolbar = UIToolbar()
            let done = UIBarButtonItem(
                title: "Done", style: .plain, target: self, action: #selector(done))
            done.accessibilityIdentifier = "keyboardDone"
            toolbar.items = [done, .flexibleSpace(), saveButton]
            toolbar.sizeToFit()
            return toolbar
        }()

        init(_ parent: CurrencyAmountField) { self.parent = parent }

        func textField(
            _ textField: UITextField, shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            guard textField.markedTextRange == nil else { return true }
            guard
                let edit = CurrencyAmount.reformatEdit(
                    currentText: textField.text ?? "", range: range, replacement: string
                )
            else { return false }
            replaceText(edit.text, selection: NSRange(location: edit.selectionOffset, length: 0), in: textField)
            return false
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            if !parent.isFocused { parent.isFocused = true }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            if parent.isFocused { parent.isFocused = false }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            guard parent.canSave else { return false }
            parent.onSave()
            return true
        }

        func textFieldShouldClear(_ textField: UITextField) -> Bool {
            replaceText("", selection: NSRange(location: 0, length: 0), in: textField)
            return false
        }

        private func replaceText(_ text: String, selection: NSRange, in textField: UITextField) {
            let previousText = textField.text ?? ""
            let previousSelection: NSRange
            if let selected = textField.selectedTextRange {
                previousSelection = NSRange(
                    location: textField.offset(from: textField.beginningOfDocument, to: selected.start),
                    length: textField.offset(from: selected.start, to: selected.end)
                )
            } else {
                previousSelection = NSRange(location: previousText.utf16.count, length: 0)
            }
            if previousText != text {
                textField.undoManager?.registerUndo(withTarget: self) { [weak textField] target in
                    guard let textField else { return }
                    target.replaceText(previousText, selection: previousSelection, in: textField)
                }
                textField.undoManager?.setActionName("Edit Amount")
            }
            textField.text = text
            parent.text = text
            if let start = textField.position(from: textField.beginningOfDocument, offset: selection.location),
               let end = textField.position(from: start, offset: selection.length) {
                textField.selectedTextRange = textField.textRange(from: start, to: end)
            }
        }

        @objc func editingChanged(_ textField: UITextField) {
            guard textField.markedTextRange == nil else { return }
            // Includes accessibility input and changes that bypass the delegate.
            let formatted = CurrencyAmount.formattedInput(textField.text ?? "")
            if textField.text != formatted { textField.text = formatted }
            parent.text = formatted
        }

        @objc private func done() {
            field?.resignFirstResponder()
            parent.isFocused = false
        }

        @objc private func save() {
            guard parent.canSave else { return }
            parent.onSave()
        }
    }
}
