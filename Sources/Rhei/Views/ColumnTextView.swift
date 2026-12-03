import AppKit

/// Keeps the text in a centred column however wide the window is.
final class ColumnTextView: NSTextView {
    /// A plain-text view in the note's font, with nothing that rewrites what is typed.
    static func plain() -> ColumnTextView {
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
        textView.insertionPointColor = Style.text
        textView.selectedTextAttributes = [.backgroundColor: Style.selection]
        return textView
    }

    override func setFrameSize(_ newSize: NSSize) {
        let width = max(100, min(Style.column, newSize.width - 2 * Style.minSideMargin))
        let inset = NSSize(width: (newSize.width - width) / 2, height: Style.topMargin)
        if textContainerInset != inset { textContainerInset = inset }
        if let container = textContainer, container.size.width != width {
            container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
        }
        super.setFrameSize(newSize)
    }

    // MARK: Caret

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
            caret.frame = NSRect(
                x: caret.frame.minX + 0.5, y: caret.frame.maxY - letters, width: caret.frame.width, height: letters
            )
        }
    }

    // MARK: Pointer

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
