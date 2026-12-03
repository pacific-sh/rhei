import SwiftUI

struct SearchResultRow: View {
    static let height: CGFloat = 32

    let line: AttributedString
    let day: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(line)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(day)
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 14))
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.primary.opacity(0.08) : .clear))
        .contentShape(Rectangle())
    }
}
