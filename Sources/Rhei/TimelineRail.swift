import SwiftUI
import RheiCore

/// A column of short dashes, one per day the note changed, the last one now.
/// Hidden until the pointer is over it, or while a past day is on screen.
/// The day on screen is darker. Hover shows the date; click or drag picks a day.
struct TimelineRail: View {
    let model: AppModel
    @State private var hoverIndex: Int?
    @State private var railHovered = false

    static let pitch: CGFloat = 8

    var body: some View {
        let items = self.items
        let selected = selectedIndex(items)
        let visible = railHovered || hoverIndex != nil || model.viewedVersion != nil

        GeometryReader { outer in
            // Built once the history is in, so it opens at the bottom (now)
            // without scrolling it there, which would also move the note.
            if model.isLoaded {
                ScrollViewReader { scroller in
                    ScrollView(.vertical, showsIndicators: false) {
                        dashes(items, selected: selected)
                            .opacity(visible ? 1 : 0)
                            .animation(.easeOut(duration: 0.15), value: visible)
                            .overlay { pointer(items) }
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
                        if hoverIndex == nil { scroller.scrollTo(selected, anchor: .center) }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { railHovered = $0 }
    }

    private func dashes(_ items: [Int?], selected: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                let dark = index == selected || index == hoverIndex
                Capsule()
                    .fill(Color(nsColor: dark ? .tertiaryLabelColor : .quaternaryLabelColor))
                    .frame(width: 20, height: 2)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.pitch)
                    .overlay(alignment: .leading) {
                        if index == hoverIndex { DateLabel(text: label(items[index])) }
                    }
                    .id(index)
            }
        }
    }

    /// Takes hover, clicks and drags over the dashes.
    private func pointer(_ items: [Int?]) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): hoverIndex = index(at: location.y, items)
                case .ended: hoverIndex = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    let index = index(at: value.location.y, items)
                    hoverIndex = index
                    model.show(day: items[index])
                }
            )
    }

    /// Days before today, then now. Today's changes are part of now.
    private var items: [Int?] {
        let today = Calendar.current.startOfDay(for: .now)
        return model.history.days.filter { $0.date < today }.map { Optional($0.id) } + [nil]
    }

    private func selectedIndex(_ items: [Int?]) -> Int {
        guard let day = model.viewingDay else { return items.count - 1 }
        return items.firstIndex(of: day) ?? items.count - 1
    }

    private func index(at y: CGFloat, _ items: [Int?]) -> Int {
        min(items.count - 1, max(0, Int(y / Self.pitch)))
    }

    private func label(_ day: Int?) -> String {
        guard let day else { return "Now" }
        return model.history.days[day].date.dayLabel
    }
}

private struct DateLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color(nsColor: Style.text))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color(nsColor: Style.panel)))
            .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            .fixedSize()
            .padding(.trailing, 2)
            // Zero width at the rail's left edge, so the label hangs out to the left.
            .frame(width: 0, alignment: .trailing)
            .allowsHitTesting(false)
    }
}

extension Date {
    /// The day and month, and the year when it is not this one.
    var dayLabel: String {
        Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
            ? formatted(.dateTime.day().month(.abbreviated))
            : formatted(.dateTime.day().month(.abbreviated).year())
    }
}
