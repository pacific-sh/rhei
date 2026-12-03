import AppKit
import SwiftUI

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

        // The window has no title bar: the column's own top margin clears the buttons.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero

        let textView = ColumnTextView.plainText()
        textView.delegate = context.coordinator
        scrollView.documentView = textView

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ColumnTextView else { return }

        context.coordinator.onChange = onChange

        if textView.string != text {
            replaceText(in: textView)
        }

        textView.isEditable = isEditable

        if !isEditable {
            giveUpFocus(of: textView)
        }

        if let command, command.id != context.coordinator.lastPerformedCommandID {
            context.coordinator.lastPerformedCommandID = command.id

            // The window and the new text are there only after this update.
            DispatchQueue.main.async {
                Self.perform(command.action, in: textView)
            }
        }
    }

    private func replaceText(in textView: NSTextView) {
        let caretLocation = textView.selectedRange().location

        textView.string = text

        if let textStorage = textView.textStorage {
            let wholeText = NSRange(location: 0, length: textStorage.length)

            textStorage.setAttributes(Style.textAttributes, range: wholeText)
        }

        let textLength = (text as NSString).length
        let caretWithinText = NSRange(location: min(caretLocation, textLength), length: 0)

        textView.setSelectedRange(caretWithinText)
    }

    private func giveUpFocus(of textView: NSTextView) {
        guard let window = textView.window, window.firstResponder === textView else { return }

        window.makeFirstResponder(nil)
    }

    private static func perform(_ action: EditorCommand.Action, in textView: NSTextView) {
        if textView.isEditable {
            textView.window?.makeFirstResponder(textView)
        }

        switch action {
        case .focus:
            break

        case .moveToEnd:
            let endOfText = NSRange(location: (textView.string as NSString).length, length: 0)

            textView.setSelectedRange(endOfText)
            scrollToEnd(of: textView)

        case .select(let range):
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        }
    }

    /// The end stays where it is only once the window has its size and all
    /// of the text is laid out.
    private static func scrollToEnd(of textView: NSTextView) {
        textView.window?.layoutIfNeeded()

        if let textContainer = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: textContainer)
        }

        textView.scrollToEndOfDocument(nil)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        var lastPerformedCommandID: UUID?

        init(onChange: @escaping (String) -> Void) {
            self.onChange = onChange
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }

            onChange(textView.string)
        }
    }
}
