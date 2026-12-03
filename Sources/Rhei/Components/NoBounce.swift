import AppKit
import SwiftUI

/// Goes behind the content of the SwiftUI scroll view that must not bounce.
struct NoBounce: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        ElasticityWatcher()
    }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class ElasticityWatcher: NSView {
        private var elasticityObservation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()

            guard let scrollView = enclosingScrollView else { return }

            Self.removeBounce(from: scrollView)

            // SwiftUI turns the bounce back on whenever it updates the scroll view.
            elasticityObservation = scrollView.observe(\.verticalScrollElasticity) { scrollView, _ in
                MainActor.assumeIsolated {
                    Self.removeBounce(from: scrollView)
                }
            }
        }

        private static func removeBounce(from scrollView: NSScrollView) {
            if scrollView.verticalScrollElasticity != .none {
                scrollView.verticalScrollElasticity = .none
            }

            if scrollView.horizontalScrollElasticity != .none {
                scrollView.horizontalScrollElasticity = .none
            }
        }
    }
}
