import SwiftUI

struct QuietTitleBar: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        TitleBarWatcher()
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
