import AppKit

final class ColumnTextView: NSTextView {
    private static let narrowestColumn: CGFloat = 100
    private static let caretNudge: CGFloat = 0.5

    static func plainText() -> ColumnTextView {
        // TextKit 1 lays the note out at once, so a jump to the end or to a
        // search hit lands exactly.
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
        textView.defaultParagraphStyle = Style.paragraphStyle
        textView.typingAttributes = Style.textAttributes
        textView.insertionPointColor = Style.text
        textView.selectedTextAttributes = [.backgroundColor: Style.selection]

        return textView
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthBetweenMargins = newSize.width - 2 * Style.minSideMargin
        let columnWidth = max(Self.narrowestColumn, min(Style.columnWidth, widthBetweenMargins))
        let centringInset = NSSize(width: (newSize.width - columnWidth) / 2, height: Style.topMargin)

        if textContainerInset != centringInset {
            textContainerInset = centringInset
        }

        if let textContainer, textContainer.size.width != columnWidth {
            textContainer.size = NSSize(width: columnWidth, height: .greatestFiniteMagnitude)
        }

        super.setFrameSize(newSize)
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        super.scrollRangeToVisible(range)

        guard let layoutManager, let textContainer else { return }

        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let lines = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)

        scrollToVisible(lines.insetBy(dx: 0, dy: -Style.topMargin))
    }

    override func updateInsertionPointStateAndRestartTimer(_ restartFlag: Bool) {
        super.updateInsertionPointStateAndRestartTimer(restartFlag)

        trimCaretToLetters()
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)

        trimCaretToLetters()
    }

    /// The system caret spans the whole line, and a line is taller than its
    /// letters, so the caret would stick up above them.
    private func trimCaretToLetters() {
        let letterHeight = ceil(Style.font.ascender - Style.font.descender)

        for caret in subviews where caret is NSTextInsertionIndicator && caret.frame.height > letterHeight {
            // The bar is drawn centred on its x; the nudge keeps it off the letter before it.
            caret.frame = NSRect(
                x: caret.frame.minX + Self.caretNudge,
                y: caret.frame.maxY - letterHeight,
                width: caret.frame.width,
                height: letterHeight
            )
        }
    }

    /// A past day is read-only, with "Back to now" in its bottom margin.
    private var footerHeight: CGFloat {
        isEditable ? 0 : Style.topMargin
    }

    private var textArea: NSRect {
        visibleRect
            .divided(atDistance: Style.headerHeight, from: .minYEdge).remainder
            .divided(atDistance: footerHeight, from: .maxYEdge).remainder
            .divided(atDistance: Style.timelineWidth, from: .maxXEdge).remainder
    }

    override func resetCursorRects() {
        addCursorRect(textArea, cursor: .iBeam)
    }

    /// The cursor rect alone leaves an arrow over the text after switching windows.
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)

        cursor(at: event)?.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        cursor(at: event)?.set()
    }

    private func cursor(at event: NSEvent) -> NSCursor? {
        let pointer = convert(event.locationInWindow, from: nil)

        guard textArea.contains(pointer) else { return .arrow }

        return isUncovered(at: event) ? .iBeam : nil
    }

    /// Beside the column, the hit lands on the clip view rather than the text view.
    private func isUncovered(at event: NSEvent) -> Bool {
        guard let scrollView = enclosingScrollView else { return false }

        return window?.contentView?.hitTest(event.locationInWindow)?.isDescendant(of: scrollView) == true
    }
}
