import SwiftUI
import AppKit

/// A single-line AppKit text field: full keyboard editing, selection, copy/paste, and
/// placeholder (□) navigation with Tab / Shift-Tab. Keypad buttons insert through
/// the controller so text lands at the caret.
struct ExpressionField: NSViewRepresentable {
    @ObservedObject var tab: CalcTab
    var textColor: Color
    var placeholderColor: Color

    func makeCoordinator() -> ExpressionFieldController {
        ExpressionFieldController(tab: tab)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 24, weight: .regular)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.lineBreakMode = .byClipping
        field.stringValue = tab.text
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Expression")
        context.coordinator.field = field
        tab.field = context.coordinator
        applyColors(field)
        DispatchQueue.main.async { context.coordinator.focus() }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.tab = tab
        tab.field = context.coordinator
        if field.stringValue != tab.text {
            context.coordinator.setText(tab.text)
        }
        applyColors(field)
    }

    private func applyColors(_ field: NSTextField) {
        field.textColor = NSColor(textColor)
        field.placeholderAttributedString = NSAttributedString(
            string: "Enter an expression",
            attributes: [.foregroundColor: NSColor(placeholderColor), .font: NSFont.systemFont(ofSize: 24)]
        )
        (field.currentEditor() as? NSTextView)?.insertionPointColor = NSColor(Palette.current(Palette.appScheme).accent)
    }
}

@MainActor
final class ExpressionFieldController: NSObject, NSTextFieldDelegate {
    weak var field: NSTextField?
    var tab: CalcTab
    private var lastSelection = NSRange(location: 0, length: 0)
    private var selectionObserver: NSObjectProtocol?

    static let placeholder = "□"

    init(tab: CalcTab) {
        self.tab = tab
        super.init()
        selectionObserver = NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let editor = self.editor, (note.object as? NSTextView) === editor else { return }
                self.lastSelection = editor.selectedRange()
            }
        }
    }

    deinit {
        if let selectionObserver { NotificationCenter.default.removeObserver(selectionObserver) }
    }

    private var editor: NSTextView? { field?.currentEditor() as? NSTextView }

    /// Makes the field first responder without selecting everything, restoring the caret.
    @discardableResult
    func focus() -> NSTextView? {
        guard let field, let window = field.window else { return nil }
        if let editor, window.firstResponder === editor { return editor }
        let saved = lastSelection
        window.makeFirstResponder(field)
        guard let editor else { return nil }
        let length = (editor.string as NSString).length
        let loc = min(saved.location, length)
        editor.setSelectedRange(NSRange(location: loc, length: min(saved.length, length - loc)))
        if saved.location == 0 && saved.length == 0 {
            editor.setSelectedRange(NSRange(location: length, length: 0))
        }
        editor.insertionPointColor = NSColor(Palette.current(Palette.appScheme).accent)
        return editor
    }

    func setText(_ text: String) {
        guard let field else { return }
        field.stringValue = text
        let end = (text as NSString).length
        lastSelection = NSRange(location: end, length: 0)
        editor?.setSelectedRange(lastSelection)
        if let r = (text as NSString).range(of: Self.placeholder).nonNotFound {
            editor?.setSelectedRange(r)
        }
    }

    // MARK: Keypad input

    /// Inserts text at the caret. `template` may contain □ placeholders; the first one is
    /// selected afterwards so typing fills it. With `needsOperand` (x^□, □!, %), a □ is
    /// added before the template when nothing precedes the caret to apply it to.
    /// If text is selected, it is wrapped: selecting "x+1" then pressing x^□ gives (x+1)^(□).
    func insert(_ template: String, needsOperand: Bool = false, isBinaryOperator: Bool = false) {
        guard let editor = focus() else {
            tab.text += template
            return
        }
        let ns = editor.string as NSString
        var range = editor.selectedRange()
        let selected = range.length > 0 ? ns.substring(with: range) : ""
        var text = template

        if isBinaryOperator && ns.length == 0 && tab.continuesFromAnswer {
            text = "ans" + template
        } else if !selected.isEmpty && selected != Self.placeholder {
            if needsOperand {
                text = (selected.count == 1 ? selected : "(\(selected))") + template
            } else if let r = text.range(of: Self.placeholder) {
                text.replaceSubrange(r, with: selected)
            }
        } else if needsOperand {
            let before = range.location > 0 ? ns.substring(with: NSRange(location: range.location - 1, length: 1)) : ""
            if !Self.endsOperand(before) { text = Self.placeholder + text }
        }

        // When the caret sits right after a placeholder we're not replacing, keep it simple.
        if range.location > ns.length { range = NSRange(location: ns.length, length: 0) }
        editor.insertText(text, replacementRange: range)

        // Select the first placeholder within what was inserted.
        let inserted = NSRange(location: range.location, length: (text as NSString).length)
        let newString = editor.string as NSString
        let hit = newString.range(of: Self.placeholder, options: [], range: inserted)
        if hit.location != NSNotFound {
            editor.setSelectedRange(hit)
        } else {
            editor.setSelectedRange(NSRange(location: NSMaxRange(inserted), length: 0))
        }
        syncText()
    }

    var textBeforeCaret: String {
        guard let editor = field?.currentEditor() as? NSTextView else { return tab.text }
        return (editor.string as NSString).substring(to: min(editor.selectedRange().location, (editor.string as NSString).length))
    }

    func deleteBackward() {
        guard let editor = focus() else { return }
        editor.deleteBackward(nil)
        syncText()
    }

    static func endsOperand(_ s: String) -> Bool {
        guard let c = s.last else { return false }
        return c.isLetter || c.isNumber || ")]!%°π∞²³.|θ".contains(c)
    }

    /// Moves the selection to the next (or previous) □. Returns false if there is none.
    @discardableResult
    func selectPlaceholder(forward: Bool) -> Bool {
        guard let editor = focus() else { return false }
        let ns = editor.string as NSString
        guard ns.length > 0 else { return false }
        let sel = editor.selectedRange()
        var hit: NSRange
        if forward {
            let start = min(NSMaxRange(sel), ns.length)
            hit = ns.range(of: Self.placeholder, options: [], range: NSRange(location: start, length: ns.length - start))
            if hit.location == NSNotFound { hit = ns.range(of: Self.placeholder) }
        } else {
            hit = ns.range(of: Self.placeholder, options: .backwards, range: NSRange(location: 0, length: sel.location))
            if hit.location == NSNotFound { hit = ns.range(of: Self.placeholder, options: .backwards) }
        }
        guard hit.location != NSNotFound else { return false }
        editor.setSelectedRange(hit)
        return true
    }

    private func syncText() {
        guard let field else { return }
        if tab.text != field.stringValue { tab.text = field.stringValue }
    }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        guard let field else { return }
        let new = field.stringValue
        // Typing an operator right after a result continues from it: "+" → "ans+".
        if tab.continuesFromAnswer, new.count == 1, "+*/^×÷".contains(new) {
            field.stringValue = "ans" + new
            editor?.setSelectedRange(NSRange(location: (field.stringValue as NSString).length, length: 0))
        }
        tab.text = field.stringValue
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)):
            tab.submit(); return true
        case #selector(NSResponder.insertTab(_:)):
            selectPlaceholder(forward: true); return true
        case #selector(NSResponder.insertBacktab(_:)):
            selectPlaceholder(forward: false); return true
        case #selector(NSResponder.cancelOperation(_:)):
            if tab.showHistory { tab.showHistory = false } else { tab.clear() }
            return true
        case #selector(NSResponder.moveUp(_:)):
            tab.recallHistory(older: true); return true
        case #selector(NSResponder.moveDown(_:)):
            tab.recallHistory(older: false); return true
        default:
            return false
        }
    }
}

private extension NSRange {
    var nonNotFound: NSRange? { location == NSNotFound ? nil : self }
}
