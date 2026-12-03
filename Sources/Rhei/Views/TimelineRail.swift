import SwiftUI
import RheiCore

/// A column of short dashes, one per day the note changed, the last one now.
/// Hidden until the pointer is over it, or while a past day is on screen.
/// The day on screen is darker. Hover shows the date; click or drag picks a day.
struct TimelineRail: View {
    let model: AppModel
    /// The dash under the pointer.
    @State private var hovered: Int?
    @State private var isPointerInside = false

    private static let pitch: CGFloat = 8

    var body: some View {
        let days = self.days
        let selected = selected(in: days)
        let isVisible = isPointerInside || hovered != nil || model.past != nil

        GeometryReader { outer in
            // Built once the history is in, so it opens at the bottom (now)
            // without scrolling it there, which would also move the note.
            if model.isLoaded {
                ScrollViewReader { scroller in
                    ScrollView(.vertical, showsIndicators: false) {
                        dashes(days, selected: selected)
                            .opacity(isVisible ? 1 : 0)
                            .animation(.easeOut(duration: 0.15), value: isVisible)
                            .overlay { pointer(days) }
                            // Mostly clear of the edge fades, so the first day and
                            // now stay visible when scrolled to the ends.
                            .padding(.vertical, 36)
                            .frame(maxWidth: .infinity, minHeight: outer.size.height)
                            .background(NoBounce())
                    }
                    // Lets the date label reach out over the note.
                    .scrollClipDisabled()
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: selected) {
                        // Picked elsewhere (search): bring it into view. Not while
                        // pointing at the rail, so dashes never move under the cursor.
                        if hovered == nil { scroller.scrollTo(selected, anchor: .center) }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { isPointerInside = $0 }
    }

    /// One dash per day, and one more for now.
    private func dashes(_ days: [History.Day], selected: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(0...days.count, id: \.self) { index in
                let isDark = index == selected || index == hovered
                Capsule()
                    .fill(Color(nsColor: isDark ? .tertiaryLabelColor : .quaternaryLabelColor))
                    .frame(width: 20, height: 2)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.pitch)
                    .overlay(alignment: .leading) {
                        if index == hovered {
                            DateLabel(text: day(at: index, in: days)?.date.dayLabel ?? "Now")
                        }
                    }
                    .id(index)
            }
        }
    }

    /// Takes hover, clicks and drags over the dashes.
    private func pointer(_ days: [History.Day]) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): hovered = index(at: location.y, in: days)
                case .ended: hovered = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    let index = index(at: value.location.y, in: days)
                    hovered = index
                    model.show(day(at: index, in: days)?.last)
                }
            )
    }

    /// Days before today, oldest first. Today's changes are part of now.
    private var days: [History.Day] {
        let today = Calendar.current.startOfDay(for: .now)
        return model.history.days.filter { $0.date < today }
    }

    /// The day a dash stands for; nil for the last dash, which is now.
    private func day(at index: Int, in days: [History.Day]) -> History.Day? {
        days.indices.contains(index) ? days[index] : nil
    }

    /// The dash of the day on screen.
    private func selected(in days: [History.Day]) -> Int {
        guard let day = model.pastDay else { return days.count }
        return days.firstIndex { $0.id == day.id } ?? days.count
    }

    private func index(at y: CGFloat, in days: [History.Day]) -> Int {
        min(days.count, max(0, Int(y / Self.pitch)))
    }
}

private struct DateLabel: View {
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
