import AppKit
import SwiftUI

/// Stops a SwiftUI scroll view from bouncing past its ends. Put it behind the
/// scroll view's content; it finds the AppKit scroll view around it.
struct NoBounce: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Finder: NSView {
        private var watch: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let scrollView = enclosingScrollView else { return }
            Self.stop(scrollView)
            // SwiftUI turns the bounce back on when it updates the scroll view.
            watch = scrollView.observe(\.verticalScrollElasticity) { scrollView, _ in
                MainActor.assumeIsolated { Self.stop(scrollView) }
            }
        }

        private static func stop(_ scrollView: NSScrollView) {
            if scrollView.verticalScrollElasticity != .none { scrollView.verticalScrollElasticity = .none }
            if scrollView.horizontalScrollElasticity != .none { scrollView.horizontalScrollElasticity = .none }
        }
    }
}
