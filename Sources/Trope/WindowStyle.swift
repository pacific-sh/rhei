import AppKit
import SwiftUI

/// Moves the window buttons in from the corner: an empty unified toolbar
/// makes the title bar taller, and macOS centres the buttons in it.
struct WindowStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowStyleView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class WindowStyleView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, window.toolbar == nil else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.toolbar = NSToolbar(identifier: "trope")
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
    }
}
