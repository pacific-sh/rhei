import SwiftUI

/// The date beside the dash under the pointer.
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
            // Zero width at the rail's left edge, so the label hangs out to the left.
            .frame(width: 0, alignment: .trailing)
            .allowsHitTesting(false)
    }
}
