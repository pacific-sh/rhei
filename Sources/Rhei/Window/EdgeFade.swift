import SwiftUI

/// As tall as the editor's margin, so text at rest is never faded.
struct EdgeFade: View {
    let edge: VerticalEdge

    var body: some View {
        LinearGradient(
            colors: [.page, .page.opacity(0)],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: Style.topMargin)
        .allowsHitTesting(false)
    }
}
