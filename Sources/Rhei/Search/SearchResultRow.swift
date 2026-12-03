import SwiftUI

/// One line that matched, with the day it was written.
struct SearchResultRow: View {
    static let height: CGFloat = 32

    let text: AttributedString
    let date: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(text).lineLimit(1)
            Spacer(minLength: 8)
            Text(date).foregroundStyle(.secondary)
        }
        .font(.system(size: 14))
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.primary.opacity(0.08) : .clear))
        .contentShape(Rectangle())
    }
}
