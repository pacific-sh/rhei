import AppKit
import SwiftUI

/// Shared by the editor and the past view, so switching between now and
/// the past does not move the text.
@MainActor
enum Style {
    static let fontSize: CGFloat = 15
    static let font = NSFont.systemFont(ofSize: fontSize)
    static let lineHeightMultiple: CGFloat = 1.35
    /// Width of the text column.
    static let column: CGFloat = 640
    static let minSideMargin: CGFloat = 32
    static let topMargin: CGFloat = 48
    /// NSTextView's default line fragment padding.
    static let linePadding: CGFloat = 5

    static var paragraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = lineHeightMultiple
        return style
    }

    static var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
    }
}

/// The note now: a plain-text editor centred in a column.
struct NoteEditor: NSViewRepresentable {
    let text: String
    let command: EditorCommand?
    let isActive: Bool
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        // The window has no title bar; the column's own top margin clears the buttons.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero

        // TextKit 1: the note is small, and its layout is immediate, so
        // jumping to the end or to a search hit lands exactly.
        let textView = ColumnTextView(usingTextLayoutManager: false)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.usesFindBar = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.font = Style.font
        textView.defaultParagraphStyle = Style.paragraph
        textView.typingAttributes = Style.attributes
        textView.insertionPointColor = .controlAccentColor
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

        textView.isEditable = isActive
        if !isActive, let window = textView.window, window.firstResponder === textView {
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
        guard textView.isEditable else { return }
        textView.window?.makeFirstResponder(textView)
        switch action {
        case .focus:
            break
        case .end:
            let end = NSRange(location: (textView.string as NSString).length, length: 0)
            textView.setSelectedRange(end)
            if let container = textView.textContainer {
                textView.layoutManager?.ensureLayout(for: container)
            }
            textView.scrollToEndOfDocument(nil)
        case .select(let range):
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
            textView.showFindIndicator(for: range)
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

/// Keeps the text in a centred column however wide the window is.
final class ColumnTextView: NSTextView {
    override func setFrameSize(_ newSize: NSSize) {
        let side = max(Style.minSideMargin, (newSize.width - Style.column) / 2)
        let inset = NSSize(width: side, height: Style.topMargin)
        if textContainerInset != inset { textContainerInset = inset }
        super.setFrameSize(newSize)
    }
}
