import SwiftUI

extension View {
    func floating(in shape: some InsettableShape, hasShadow: Bool = false) -> some View {
        background {
            if hasShadow {
                shape.fill(Color.panel).shadow(color: .black.opacity(0.15), radius: 20, y: 8)
            } else {
                shape.fill(Color.panel)
            }
        }
        .overlay(shape.strokeBorder(Color.hairline, lineWidth: 0.5))
    }
}
