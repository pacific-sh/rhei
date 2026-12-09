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

    @Test("An arrow left over the text, in the column or the margin, turns into an I-beam", arguments: [400, 20])
    func iBeamOverTheText(x: CGFloat) {
        #expect(cursor(afterMovingTo: NSPoint(x: x, y: 200), from: .arrow) == .iBeam)
    }

    @Test("The pointer is an arrow over the header and the timeline", arguments: [NSPoint(x: 400, y: 390), NSPoint(x: 790, y: 200)])
    func arrowOverTheControls(at point: NSPoint) {
        #expect(cursor(afterMovingTo: point, from: .iBeam) == .arrow)
    }

    @Test("The title bar over the text still drags the window")
    func titleBarOverTheTextDragsTheWindow() {
        #expect(ColumnTextView.plainText().mouseDownCanMoveWindow)
    }

    @Test("A view floating above the text keeps its own pointer")
    func floatingViewKeepsItsPointer() {
        let panel = NSView(frame: NSRect(x: 300, y: 100, width: 200, height: 200))

        #expect(cursor(afterMovingTo: NSPoint(x: 400, y: 200), from: .arrow, under: panel) == .arrow)
    }

    private func cursor(afterMovingTo point: NSPoint, from startingCursor: NSCursor, under floatingView: NSView? = nil) -> NSCursor {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        let textView = ColumnTextView.plainText()

        scrollView.documentView = textView
        textView.setFrameSize(scrollView.contentSize)
        textView.string = Array(repeating: "line", count: 100).joined(separator: "\n")

        window.contentView = NSView(frame: scrollView.frame)
        window.contentView?.addSubview(scrollView)

        if let floatingView {
            window.contentView?.addSubview(floatingView)
        }

        startingCursor.set()
        textView.mouseMoved(with: .mouseEvent(
            with: .mouseMoved,
            location: point,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        )!)

        return NSCursor.current
    }
}
