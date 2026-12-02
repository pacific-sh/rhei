import AppKit
import SwiftUI

/// Hides the title bar and the coloured window buttons; `WindowButtons`
/// draws grey ones that show on hover.
struct WindowStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowStyleView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class WindowStyleView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = Style.background
        window.isMovableByWindowBackground = false
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = true
        }
    }
}

/// Close, minimise and full screen as three grey dots in the corner,
/// visible only while the pointer is near them. Over the dots themselves,
/// each shows its symbol, as the system buttons do.
struct WindowButtons: View {
    @State private var hovering = false
    @State private var overDots = false

    var body: some View {
        HStack(spacing: 8) {
            dot("xmark") { $0.performClose(nil) }
            dot("minus") { $0.miniaturize(nil) }
            dot("arrow.up.left.and.arrow.down.right") { $0.toggleFullScreen(nil) }
        }
        .onHover { overDots = $0 }
        .opacity(hovering ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: hovering)
        // Centred in the header.
        .padding(EdgeInsets(top: Style.header / 2 - 6, leading: 20, bottom: Style.header / 2 - 6, trailing: 20))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private func dot(_ symbol: String, _ action: @escaping (NSWindow) -> Void) -> some View {
        Button {
            if let window = NSApp.keyWindow ?? NSApp.mainWindow { action(window) }
        } label: {
            Circle()
                .fill(Color(nsColor: .tertiaryLabelColor))
                .frame(width: 12, height: 12)
                .overlay {
                    if overDots {
                        Image(systemName: symbol)
                            .font(.system(size: 6.5, weight: .bold))
                            .foregroundStyle(Color(nsColor: Style.background))
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

/// A strip along the top edge that moves the window, since there is no title bar.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class DragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
