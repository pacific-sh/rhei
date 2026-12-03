import AppKit
import SwiftUI

/// Something an editor should do once: put the cursor somewhere, or take focus.
struct EditorCommand: Equatable {
    enum Action: Equatable {
        case end
        case select(NSRange)
        case focus
    }

    let id = UUID()
    let action: Action

    init(_ action: Action) {
        self.action = action
    }

    /// Selects the first place `line` appears in `text`; nil when it does not.
    static func select(_ line: String, in text: String) -> EditorCommand? {
        text.range(of: line).map { EditorCommand(.select(NSRange($0, in: text))) }
    }
}

/// Plain text in a column. Read-only when showing the past.
struct NoteEditor: NSViewRepresentable {
    let text: String
    let command: EditorCommand?
    var isEditable = false
    var onChange: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
        scrollView.borderType = .noBorder
        // The window has no title bar; the column's own top margin clears the buttons.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero

        let textView = ColumnTextView.plain()
        textView.delegate = context.coordinator
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ColumnTextView else { return }
        context.coordinator.onChange = onChange

        if textView.string != text {
            let selection = textView.selectedRange()
            textView.string = text
            if let storage = textView.textStorage {
                storage.setAttributes(Style.attributes, range: NSRange(location: 0, length: storage.length))
            }
            let length = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
        }

        textView.isEditable = isEditable
        if !isEditable, let window = textView.window, window.firstResponder === textView {
            window.makeFirstResponder(nil)
        }

        if let command, command.id != context.coordinator.lastCommand {
            context.coordinator.lastCommand = command.id
            // After this update's layout, so the window and the text exist.
            DispatchQueue.main.async {
                Self.perform(command.action, on: textView)
            }
        }
    }

    private static func perform(_ action: EditorCommand.Action, on textView: NSTextView) {
        if textView.isEditable { textView.window?.makeFirstResponder(textView) }
        switch action {
        case .focus:
            break
        case .end:
            let end = NSRange(location: (textView.string as NSString).length, length: 0)
            textView.setSelectedRange(end)
            // The end is where it will stay only once the window has its
            // size and all of the text is laid out.
            textView.window?.layoutIfNeeded()
            if let container = textView.textContainer {
                textView.layoutManager?.ensureLayout(for: container)
            }
            textView.scrollToEndOfDocument(nil)
        case .select(let range):
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        var lastCommand: UUID?

        init(onChange: @escaping (String) -> Void) {
            self.onChange = onChange
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            onChange(textView.string)
        }
    }
}
