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

    /// On a past day the bottom margin holds "Back to now", so the pointer
    /// is an arrow there, as it is in the header that moves the window.
    private var footerHeight: CGFloat {
        isEditable ? 0 : Style.topMargin
    }

    override func resetCursorRects() {
        var textArea = visibleRect
        textArea.origin.y += Style.headerHeight
        textArea.size.height = max(0, textArea.height - Style.headerHeight - footerHeight)

        addCursorRect(textArea, cursor: .iBeam)
    }

    /// The cursor rect sets the I-beam only as the pointer crosses into the
    /// text, so an arrow that comes back meanwhile, as it can after
    /// switching windows, would stay until the pointer left the text.
    override func mouseMoved(with event: NSEvent) {
        if isOverHeaderOrFooter(event) {
            NSCursor.arrow.set()
        } else {
            super.mouseMoved(with: event)

            if isTextUnderPointer(event) {
                NSCursor.iBeam.set()
            }
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isOverHeaderOrFooter(event) {
            NSCursor.arrow.set()
        } else {
            super.cursorUpdate(with: event)
        }
    }

    private func isOverHeaderOrFooter(_ event: NSEvent) -> Bool {
        guard let window else { return false }

        let pointerHeight = event.locationInWindow.y
        let isOverHeader = window.frame.height - pointerHeight < Style.headerHeight
        let isOverFooter = pointerHeight < footerHeight

        return isOverHeader || isOverFooter
    }

    /// The timeline, the search and "Back to now" float over the text. Off
    /// the column, a hit lands on the clip view rather than the text view.
    private func isTextUnderPointer(_ event: NSEvent) -> Bool {
        guard let scrollView = enclosingScrollView,
              let contentView = window?.contentView,
              let frameView = contentView.superview
        else { return false }

        let isOverTextView = bounds.contains(convert(event.locationInWindow, from: nil))
        let viewUnderPointer = contentView.hitTest(frameView.convert(event.locationInWindow, from: nil))

        return isOverTextView && viewUnderPointer?.isDescendant(of: scrollView) == true
    }
}
