import AppKit
import Testing
@testable import Rhei

@MainActor
struct ColumnTextViewTests {
    @Test("The line typed at the end stays above the bottom fade")
    func typingAtTheEndStaysAboveTheFade() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        let textView = ColumnTextView.plainText()
        scrollView.documentView = textView
        textView.frame.size = scrollView.contentSize

        textView.string = Array(repeating: "line", count: 100).joined(separator: "\n")
        textView.moveToEndOfDocument(nil)

        for typed in ["\n", "more", "\n", "more"] {
            textView.insertText(typed, replacementRange: textView.selectedRange())
        }

        #expect(scrollView.contentView.bounds.maxY == textView.frame.maxY)
    }
}
