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

    @Test(
        "The arrow over the text turns back into an I-beam as the pointer moves",
        arguments: [NSPoint(x: 400, y: 200), NSPoint(x: 20, y: 200)]
    )
    func pointerMovingOverTheTextIsAnIBeam(over point: NSPoint) {
        let (window, textView) = textInWindow()

        NSCursor.arrow.set()
        textView.mouseMoved(with: pointerMove(to: point, in: window))

        #expect(NSCursor.current == NSCursor.iBeam)
    }

    @Test("The pointer over a view floating above the text stays as it is")
    func pointerOverAViewAboveTheTextIsLeftAlone() {
        let (window, textView) = textInWindow()
        let panel = NSView(frame: NSRect(x: 300, y: 100, width: 200, height: 200))
        window.contentView?.addSubview(panel)

        NSCursor.arrow.set()
        textView.mouseMoved(with: pointerMove(to: NSPoint(x: 400, y: 200), in: window))

        #expect(NSCursor.current == NSCursor.arrow)
    }

    private func textInWindow() -> (NSWindow, ColumnTextView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        let scrollView = NSScrollView(frame: content.bounds)
        let textView = ColumnTextView.plainText()

        scrollView.documentView = textView
        textView.setFrameSize(scrollView.contentSize)
        content.addSubview(scrollView)
        window.contentView = content

        textView.string = Array(repeating: "line", count: 100).joined(separator: "\n")

        return (window, textView)
    }

    private func pointerMove(to point: NSPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: .mouseMoved,
            location: point,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        )!
    }
}
