import AppKit
import SwiftUI

/// A transparent title bar over the note, with the system's own window
/// buttons, shown only while the pointer is in the title bar. A compact
/// empty toolbar makes the title bar a little taller, so the buttons sit
/// further in from the corner.
struct WindowStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowStyleView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class WindowStyleView: NSView {
    private weak var titlebar: NSView?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, titlebar == nil else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.toolbar = NSToolbar(identifier: "rhei")
        window.toolbarStyle = .unifiedCompact
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = Style.background
        // Setting the toolbar rebuilds the title bar; reach for it after that.
        DispatchQueue.main.async { [weak self] in self?.watchTitlebar() }
    }

    private func watchTitlebar() {
        guard let bar = window?.standardWindowButton(.closeButton)?.superview else { return }
        titlebar = bar
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        bar.addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
        showButtons(false, animated: false)
    }

    override func mouseEntered(with event: NSEvent) { showButtons(true, animated: true) }
    override func mouseExited(with event: NSEvent) { showButtons(false, animated: true) }

    private func showButtons(_ show: Bool, animated: Bool) {
        let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let buttons = types.compactMap { window?.standardWindowButton($0) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.15 : 0
            for button in buttons { button.animator().alphaValue = show ? 1 : 0 }
        }
    }
}
