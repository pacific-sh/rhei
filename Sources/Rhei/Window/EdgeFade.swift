import SwiftUI

/// Text fades out as it scrolls to the top or bottom edge. As tall as the
/// editor's margins, so text at rest is never faded.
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
