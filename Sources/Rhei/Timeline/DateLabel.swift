import SwiftUI

struct DateLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .floating(in: Capsule())
            .fixedSize()
            .padding(.trailing, 2)
            .hangingLeftOfItsAnchor()
            .allowsHitTesting(false)
    }
}

private extension View {
    /// A zero-width frame at the anchor's left edge lets the label reach out
    /// over the note without taking room in the rail.
    func hangingLeftOfItsAnchor() -> some View {
        frame(width: 0, alignment: .trailing)
    }
}
