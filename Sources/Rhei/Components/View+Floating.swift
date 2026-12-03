import SwiftUI

extension View {
    /// The panel colour with a hairline border, for what floats above the page.
    func floating(in shape: some InsettableShape, shadow: Bool = false) -> some View {
        background {
            if shadow {
                shape.fill(Color.panel).shadow(color: .black.opacity(0.15), radius: 20, y: 8)
            } else {
                shape.fill(Color.panel)
            }
        }
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}
