import SwiftUI
import UIKit
import XCTest
@testable import MoneyFinder

final class CurrencyAmountFieldTests: XCTestCase {
    @MainActor
    func testDelegateInsertionGroupsTextAndUpdatesBindingAndCaret() throws {
        let harness = Harness(text: "123")
        try setSelection(NSRange(location: 3, length: 0), in: harness.field)

        let usesUIKitDefaultEdit = harness.edit(
            range: NSRange(location: 3, length: 0), replacement: "4"
        )

        let expected = CurrencyAmount.formattedInput("1234")
        XCTAssertFalse(usesUIKitDefaultEdit)
        XCTAssertEqual(harness.field.text, expected)
        XCTAssertEqual(harness.values.text, expected)
        XCTAssertEqual(try selection(in: harness.field), NSRange(location: expected.utf16.count, length: 0))
    }

    @MainActor
    func testMiddleInsertionPreservesItsPositionInsteadOfJumpingToEnd() throws {
        let harness = Harness(text: "123")
        try setSelection(NSRange(location: 1, length: 0), in: harness.field)
        let expected = try XCTUnwrap(CurrencyAmount.reformatEdit(
            currentText: "123", range: NSRange(location: 1, length: 0), replacement: "9"
        ))

        XCTAssertFalse(harness.edit(range: NSRange(location: 1, length: 0), replacement: "9"))

        XCTAssertEqual(harness.field.text, expected.text)
        XCTAssertEqual(harness.values.text, expected.text)
        XCTAssertEqual(try selection(in: harness.field), NSRange(location: expected.selectionOffset, length: 0))
        XCTAssertLessThan(expected.selectionOffset, expected.text.utf16.count)
    }

    @MainActor
    func testClearUndoAndRedoRestoreTextBindingAndSelection() throws {
        let original = CurrencyAmount.formattedInput("1234")
        let harness = Harness(text: original)
        let originalSelection = NSRange(location: 2, length: 2)
        try setSelection(originalSelection, in: harness.field)

        harness.field.localUndoManager.beginUndoGrouping()
        let usesUIKitDefaultClear = harness.coordinator.textFieldShouldClear(harness.field)
        harness.field.localUndoManager.endUndoGrouping()

        XCTAssertFalse(usesUIKitDefaultClear)
        XCTAssertEqual(harness.field.text, "")
        XCTAssertEqual(harness.values.text, "")
        XCTAssertEqual(try selection(in: harness.field), NSRange(location: 0, length: 0))
        XCTAssertTrue(harness.field.localUndoManager.canUndo)

        harness.field.localUndoManager.undo()

        XCTAssertEqual(harness.field.text, original)
        XCTAssertEqual(harness.values.text, original)
        XCTAssertEqual(try selection(in: harness.field), originalSelection)
        XCTAssertTrue(harness.field.localUndoManager.canRedo)

        harness.field.localUndoManager.redo()

        XCTAssertEqual(harness.field.text, "")
        XCTAssertEqual(harness.values.text, "")
        XCTAssertEqual(try selection(in: harness.field), NSRange(location: 0, length: 0))
    }

    @MainActor
    func testTypingUndoAndRedoUpdateTheSwiftUIBinding() throws {
        let harness = Harness(text: "123")
        try setSelection(NSRange(location: 3, length: 0), in: harness.field)
        XCTAssertFalse(harness.edit(range: NSRange(location: 3, length: 0), replacement: "4"))

        harness.field.localUndoManager.undo()
        XCTAssertEqual(harness.field.text, "123")
        XCTAssertEqual(harness.values.text, "123")
        XCTAssertEqual(try selection(in: harness.field), NSRange(location: 3, length: 0))

        harness.field.localUndoManager.redo()
        let expected = CurrencyAmount.formattedInput("1234")
        XCTAssertEqual(harness.field.text, expected)
        XCTAssertEqual(harness.values.text, expected)
        XCTAssertEqual(try selection(in: harness.field), NSRange(location: expected.utf16.count, length: 0))
    }

    @MainActor
    func testFocusCallbacksKeepTheSwiftUIBindingInSync() {
        let harness = Harness(text: "")
        XCTAssertFalse(harness.values.isFocused)

        harness.coordinator.textFieldDidBeginEditing(harness.field)
        XCTAssertTrue(harness.values.isFocused)
        harness.coordinator.textFieldDidBeginEditing(harness.field)
        XCTAssertTrue(harness.values.isFocused)

        harness.coordinator.textFieldDidEndEditing(harness.field)
        XCTAssertFalse(harness.values.isFocused)
        harness.coordinator.textFieldDidEndEditing(harness.field)
        XCTAssertFalse(harness.values.isFocused)
    }

    @MainActor
    func testReturnOnlySavesWhenValidationAllowsIt() {
        let invalid = Harness(text: "", canSave: false)
        XCTAssertFalse(invalid.coordinator.textFieldShouldReturn(invalid.field))
        XCTAssertEqual(invalid.values.saveCount, 0)

        let valid = Harness(text: "123", canSave: true)
        XCTAssertTrue(valid.coordinator.textFieldShouldReturn(valid.field))
        XCTAssertEqual(valid.values.saveCount, 1)
    }

    @MainActor
    func testBypassedDelegateChangesAreFormattedWithoutHidingInvalidInput() {
        let harness = Harness(text: "")
        harness.field.text = "1234"
        harness.coordinator.editingChanged(harness.field)
        XCTAssertEqual(harness.field.text, CurrencyAmount.formattedInput("1234"))
        XCTAssertEqual(harness.values.text, harness.field.text)

        harness.field.text = "1234oops"
        harness.coordinator.editingChanged(harness.field)
        XCTAssertEqual(harness.field.text, "1234oops")
        XCTAssertEqual(harness.values.text, "1234oops")
        XCTAssertThrowsError(try CurrencyAmount.parseMinorUnits(
            harness.values.text, profile: CurrencyProfile(code: "USD", fractionDigits: 2)
        )) { error in
            XCTAssertEqual(error as? CurrencyInputError, .invalid)
        }
    }

    @MainActor
    func testInvalidEditRangeDoesNotMutateTextOrRegisterUndo() {
        let harness = Harness(text: "123")
        XCTAssertFalse(harness.coordinator.textField(
            harness.field, shouldChangeCharactersIn: NSRange(location: 4, length: 0), replacementString: "9"
        ))
        XCTAssertEqual(harness.field.text, "123")
        XCTAssertEqual(harness.values.text, "123")
        XCTAssertFalse(harness.field.localUndoManager.canUndo)
    }

    @MainActor
    private func setSelection(_ range: NSRange, in field: UITextField) throws {
        let start = try XCTUnwrap(field.position(from: field.beginningOfDocument, offset: range.location))
        let end = try XCTUnwrap(field.position(from: start, offset: range.length))
        field.selectedTextRange = try XCTUnwrap(field.textRange(from: start, to: end))
    }

    @MainActor
    private func selection(in field: UITextField) throws -> NSRange {
        let selected = try XCTUnwrap(field.selectedTextRange)
        return NSRange(
            location: field.offset(from: field.beginningOfDocument, to: selected.start),
            length: field.offset(from: selected.start, to: selected.end)
        )
    }

    private final class Values {
        var text: String
        var isFocused = false
        var saveCount = 0

        init(text: String) { self.text = text }
    }

    @MainActor
    private struct Harness {
        let values: Values
        let field: UndoTextField
        let coordinator: CurrencyAmountField.Coordinator

        init(text: String, canSave: Bool = true) {
            let values = Values(text: text)
            self.values = values
            let view = CurrencyAmountField(
                text: Binding(get: { values.text }, set: { values.text = $0 }),
                isFocused: Binding(get: { values.isFocused }, set: { values.isFocused = $0 }),
                currency: CurrencyProfile(code: "USD", fractionDigits: 2),
                canSave: canSave,
                onSave: { values.saveCount += 1 }
            )
            coordinator = view.makeCoordinator()
            field = UndoTextField(frame: .zero)
            field.text = text
            field.localUndoManager.groupsByEvent = false
            field.delegate = coordinator
            coordinator.field = field
        }

        func edit(range: NSRange, replacement: String) -> Bool {
            field.localUndoManager.beginUndoGrouping()
            defer { field.localUndoManager.endUndoGrouping() }
            return coordinator.textField(field, shouldChangeCharactersIn: range, replacementString: replacement)
        }
    }

    @MainActor
    private final class UndoTextField: UITextField {
        let localUndoManager = UndoManager()
        override var undoManager: UndoManager? { localUndoManager }
    }
}
