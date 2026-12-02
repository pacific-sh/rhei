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
}

/// Plain text in a column. Read-only when showing the past.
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
        scrollView.hasVerticalScroller = false
        // Stops dead at the top and bottom, no rubber band.
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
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
        textView.textContainer?.widthTracksTextView = false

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
        // The caret in the text colour, not the accent blue.
        textView.insertionPointColor = Style.text
        textView.selectedTextAttributes = [.backgroundColor: Style.selection]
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
        if textView.isEditable { textView.window?.makeFirstResponder(textView) }
        switch action {
        case .focus:
            break
        case .end:
            let end = NSRange(location: (textView.string as NSString).length, length: 0)
            textView.setSelectedRange(end)
            scrollToEnd(textView, attempts: 20)
        case .select(let range):
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        }
    }

    /// At launch the view may not have its size yet; wait for it, or the
    /// scroll lands on a layout that is about to change.
    private static func scrollToEnd(_ textView: NSTextView, attempts: Int) {
        let laidOut = textView.frame.width > 0 && (textView.enclosingScrollView?.contentView.bounds.height ?? 0) > 0
        guard laidOut || attempts == 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { scrollToEnd(textView, attempts: attempts - 1) }
            return
        }
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
        textView.scrollToEndOfDocument(nil)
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
        let width = max(100, min(Style.column, newSize.width - 2 * Style.minSideMargin))
        let inset = NSSize(width: (newSize.width - width) / 2, height: Style.topMargin)
        if textContainerInset != inset { textContainerInset = inset }
        if let container = textContainer, container.size.width != width {
            container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
        }
        super.setFrameSize(newSize)
    }

    // The system caret spans the whole line, and lines are taller than the
    // font (Left's spacing, added above the letters), so it sticks up past
    // them. Keep the system caret, trimmed to the letters.

    override func updateInsertionPointStateAndRestartTimer(_ restartFlag: Bool) {
        super.updateInsertionPointStateAndRestartTimer(restartFlag)
        trimCaret()
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        trimCaret()
    }

    private func trimCaret() {
        let letters = ceil(Style.font.ascender - Style.font.descender)
        for caret in subviews where caret is NSTextInsertionIndicator && caret.frame.height > letters {
            // The bar is drawn centred on its x; nudging it right keeps it
            // off the letter before it (half a point is enough).
            caret.frame = NSRect(x: caret.frame.minX + 0.5, y: caret.frame.maxY - letters, width: caret.frame.width, height: letters)
        }
    }

    // The pointer is an arrow, not a caret, in the header (it moves the
    // window) and, on a past day, in the bottom margin (Back to now sits there).

    /// Bottom strip without a caret: only on a past day, which is read-only.
    private var footer: CGFloat { isEditable ? 0 : Style.topMargin }

    override func resetCursorRects() {
        var rect = visibleRect
        rect.origin.y += Style.header
        rect.size.height = max(0, rect.height - Style.header - footer)
        addCursorRect(rect, cursor: .iBeam)
    }

    override func mouseMoved(with event: NSEvent) {
        if isOutsideText(event) { NSCursor.arrow.set() } else { super.mouseMoved(with: event) }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isOutsideText(event) { NSCursor.arrow.set() } else { super.cursorUpdate(with: event) }
    }

    private func isOutsideText(_ event: NSEvent) -> Bool {
        guard let window else { return false }
        let y = event.locationInWindow.y
        return window.frame.height - y < Style.header || y < footer
    }
}
