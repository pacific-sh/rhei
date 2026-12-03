import RheiNote
import SwiftUI

struct TimelineRail: View {
    private static let dashPitch: CGFloat = 8
    private static let dashSize = CGSize(width: 20, height: 2)
    private static let clearanceFromEdgeFades: CGFloat = 36

    let note: Note
    let navigation: Navigation

    @State private var hoveredDash: Int?
    @State private var isPointerInRail = false

    var body: some View {
        let pastDays = self.pastDays
        let selectedDash = dash(showing: navigation.pastDay, among: pastDays)
        let isVisible = isPointerInRail || hoveredDash != nil || navigation.pastVersion != nil

        GeometryReader { rail in
            // Built only once the history is in, so that it opens at the
            // bottom without being scrolled there, which would move the note too.
            if note.isLoaded {
                ScrollViewReader { scroller in
                    ScrollView(.vertical, showsIndicators: false) {
                        dashes(for: pastDays, selectedDash: selectedDash)
                            .opacity(isVisible ? 1 : 0)
                            .animation(.easeOut(duration: 0.15), value: isVisible)
                            .overlay { pointerCatcher(over: pastDays) }
                            .padding(.vertical, Self.clearanceFromEdgeFades)
                            .frame(maxWidth: .infinity, minHeight: rail.size.height)
                            .background(NoBounce())
                    }
                    .scrollClipDisabled()
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: selectedDash) {
                        let isPickedElsewhere = hoveredDash == nil

                        // Dashes must never move under the pointer.
                        if isPickedElsewhere {
                            scroller.scrollTo(selectedDash, anchor: .center)
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { isPointerInRail = $0 }
    }

    /// Today's changes are part of now.
    private var pastDays: [History.Day] {
        let startOfToday = Calendar.current.startOfDay(for: .now)

        return note.history.days.filter { $0.date < startOfToday }
    }

    private func dashes(for pastDays: [History.Day], selectedDash: Int) -> some View {
        let nowDash = pastDays.count

        return VStack(spacing: 0) {
            ForEach(0...nowDash, id: \.self) { dash in
                let isHighlighted = dash == selectedDash || dash == hoveredDash

                Capsule()
                    .fill(Color(nsColor: isHighlighted ? .tertiaryLabelColor : .quaternaryLabelColor))
                    .frame(width: Self.dashSize.width, height: Self.dashSize.height)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.dashPitch)
                    .overlay(alignment: .leading) {
                        if dash == hoveredDash {
                            DateLabel(text: label(for: dash, among: pastDays))
                        }
                    }
                    .id(dash)
            }
        }
    }

    private func pointerCatcher(over pastDays: [History.Day]) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onContinuousHover { hover in
                switch hover {
                case .active(let pointer):
                    hoveredDash = dash(at: pointer.y, among: pastDays)

                case .ended:
                    hoveredDash = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    let dash = dash(at: drag.location.y, among: pastDays)

                    hoveredDash = dash
                    show(dash, among: pastDays)
                }
            )
    }

    private func show(_ dash: Int, among pastDays: [History.Day]) {
        if let pastDay = pastDay(at: dash, among: pastDays) {
            navigation.show(pastDay.lastVersion)
        } else {
            navigation.returnToNow()
        }
    }

    private func label(for dash: Int, among pastDays: [History.Day]) -> String {
        pastDay(at: dash, among: pastDays)?.date.dayLabel ?? "Now"
    }

    private func pastDay(at dash: Int, among pastDays: [History.Day]) -> History.Day? {
        pastDays.indices.contains(dash) ? pastDays[dash] : nil
    }

    private func dash(showing day: History.Day?, among pastDays: [History.Day]) -> Int {
        let nowDash = pastDays.count

        guard let day else { return nowDash }

        return pastDays.firstIndex { $0.id == day.id } ?? nowDash
    }

    private func dash(at height: CGFloat, among pastDays: [History.Day]) -> Int {
        let nowDash = pastDays.count
        let dashUnderPointer = Int(height / Self.dashPitch)

        return min(nowDash, max(0, dashUnderPointer))
    }
}
