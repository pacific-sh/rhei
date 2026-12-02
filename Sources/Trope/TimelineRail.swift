import SwiftUI
import TropeCore

/// One tick per day the note changed, oldest at the top, now at the bottom.
/// Hover shows the date; click or drag shows the note as it was that day.
struct TimelineRail: View {
    let model: AppModel
    /// nil: not hovering. .some(nil): hovering now. .some(day).
    @State private var hover: Int??

    var body: some View {
        GeometryReader { geometry in
            let days = model.history.days
            let layout = RailLayout(count: days.count, height: geometry.size.height)
            let selected = model.viewingDay
            let label = hover ?? model.debugHover ?? selected.map { Optional($0) }

            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let right = size.width - 9
                    for day in days {
                        context.stroke(tick(y: layout.y(day.id), right: right, length: 5), with: .color(.secondary.opacity(0.35)), lineWidth: 1)
                    }
                    if let selected {
                        context.stroke(tick(y: layout.y(selected), right: right, length: 12), with: .color(.primary), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                }

                if let target = label {
                    Text(text(for: target, days: days))
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor)))
                        .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                        .fixedSize()
                        .frame(width: 200, alignment: .trailing)
                        .position(x: -90, y: target.map(layout.y) ?? layout.nowY)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): hover = .some(layout.day(at: point.y))
                case .ended: hover = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let day = layout.day(at: value.location.y)
                        hover = .some(day)
                        model.show(day: day)
                    }
            )
        }
    }

    private func tick(y: CGFloat, right: CGFloat, length: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: right - length, y: y))
        path.addLine(to: CGPoint(x: right, y: y))
        return path
    }

    private func text(for target: Int?, days: [History.Day]) -> String {
        guard let target else { return "Now" }
        let date = days[target].date
        return Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
            ? date.formatted(.dateTime.day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

/// Maps days to heights and back. Now sits below the last day.
struct RailLayout {
    let count: Int
    let height: CGFloat
    let top: CGFloat = 52
    var nowY: CGFloat { height - 22 }
    var bottom: CGFloat { nowY - 28 }

    func y(_ day: Int) -> CGFloat {
        count <= 1 ? bottom : top + (bottom - top) * CGFloat(day) / CGFloat(count - 1)
    }

    /// The day nearest to a height, or nil for now.
    func day(at y: CGFloat) -> Int? {
        guard count > 0, y < (bottom + nowY) / 2 else { return nil }
        guard count > 1 else { return 0 }
        let fraction = (y - top) / (bottom - top)
        return min(count - 1, max(0, Int((fraction * CGFloat(count - 1)).rounded())))
    }
}
