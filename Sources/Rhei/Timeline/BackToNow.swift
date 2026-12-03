import SwiftUI

/// On a past day, a way back to the note as it is now (Esc does the same).
struct BackToNow: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text("Back to now")
                .font(.system(size: 13))
                .foregroundStyle(isHovered ? Color.ink : Color(nsColor: .secondaryLabelColor))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .floating(in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
