import AppKit
import SwiftUI

struct QuietTitleBar: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        TitleBarWatcher()
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

private final class TitleBarWatcher: NSView {
    private static let fadeDuration: TimeInterval = 0.15

    private weak var titleBar: NSView?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard let window, titleBar == nil else { return }

        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)

        // An empty compact toolbar makes the title bar taller, which moves
        // the buttons in from the corner.
        window.toolbar = NSToolbar(identifier: "rhei")
        window.toolbarStyle = .unifiedCompact

        window.titlebarSeparatorStyle = .none
        window.backgroundColor = Style.background

        // Setting the toolbar rebuilds the title bar, so it is there only afterwards.
        DispatchQueue.main.async { [weak self] in
            self?.watchPointerInTitleBar()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        setWindowButtonsVisible(true, animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        setWindowButtonsVisible(false, animated: true)
    }

    private func watchPointerInTitleBar() {
        guard let titleBar = window?.standardWindowButton(.closeButton)?.superview else { return }

        self.titleBar = titleBar

        let wholeTitleBarAlways: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]

        titleBar.addTrackingArea(NSTrackingArea(rect: .zero, options: wholeTitleBarAlways, owner: self))
        setWindowButtonsVisible(false, animated: false)
    }

    private func setWindowButtonsVisible(_ isVisible: Bool, animated: Bool) {
        let buttonTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let windowButtons = buttonTypes.compactMap { window?.standardWindowButton($0) }

        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = animated ? Self.fadeDuration : 0

            for button in windowButtons {
                button.animator().alphaValue = isVisible ? 1 : 0
            }
        }
    }
}
