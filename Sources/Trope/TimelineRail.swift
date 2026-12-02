import SwiftUI
import TropeCore

/// The thin rail on the right: one tick per day the note changed, oldest at
/// the top, now at the bottom. Hover to see the date, click or drag to look
/// at the note as it was. Ticks are spaced by days written, not calendar
/// days, so quiet months take no room.
struct TimelineRail: View {
    let model: AppModel
    /// nil: not hovering. .some(nil): hovering now. .some(day).
    @State private var hover: Int??

    var body: some View {
        GeometryReader { geometry in
            let days = model.history.days
            let layout = RailLayout(count: days.count, height: geometry.size.height)
            let months = monthStarts(days)
            let selected = model.viewingDay
            let marks = model.markedDays
            let shownHover = hover ?? model.debugHover

            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let right = size.width - 9
                    for day in days {
                        let y = layout.y(day.id)
                        var length = 3 + min(6, log2(Double(day.edits) + 1) * 1.5)
                        var color = Color.secondary.opacity(0.3)
                        if months.contains(day.id) {
                            length = max(length, 9)
                            color = Color.secondary.opacity(0.55)
                        }
                        if marks.contains(day.id) {
                            length = 12
                            color = Color.orange
                        }
                        context.stroke(tick(y: y, right: right, length: length), with: .color(color), lineWidth: 1)
                    }
                    if let selected {
                        context.stroke(tick(y: layout.y(selected), right: right + 2, length: 16), with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    }
                    let dot = CGRect(x: right - 5, y: layout.nowY - 2.5, width: 5, height: 5)
                    if selected == nil {
                        context.fill(Path(ellipseIn: dot), with: .color(.accentColor))
                    } else {
                        context.stroke(Path(ellipseIn: dot), with: .color(.secondary), lineWidth: 1)
                    }
                }

                if shownHover != nil {
                    ForEach(spaced(months, days: days, layout: layout), id: \.self) { day in
                        let label = monthLabel(days[day], days: days)
                        Text(label)
                            .font(.system(size: 9, weight: label.count == 4 ? .semibold : .medium))
                            .foregroundStyle(label.count == 4 ? .secondary : .tertiary)
                            .fixedSize()
                            .frame(width: 80, alignment: .trailing)
                            .position(x: -32, y: layout.y(day))
                    }
                }

                if let target = shownHover {
                    DatePill(text: label(for: target, days: days))
                        .frame(width: 220, alignment: .trailing)
                        .position(x: -100, y: target.map(layout.y) ?? layout.nowY)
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
            .help(statusText)
        }
    }

    private func tick(y: CGFloat, right: CGFloat, length: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: right - length, y: y))
        path.addLine(to: CGPoint(x: right, y: y))
        return path
    }

    private func monthStarts(_ days: [History.Day]) -> Set<Int> {
        var starts: Set<Int> = []
        let calendar = Calendar.current
        for day in days where day.id == 0 || !calendar.isDate(day.date, equalTo: days[day.id - 1].date, toGranularity: .month) {
            starts.insert(day.id)
        }
        return starts
    }

    /// Month starts far enough apart that their labels do not overlap.
    /// Years are placed first, so a crowded stretch never hides one.
    private func spaced(_ months: Set<Int>, days: [History.Day], layout: RailLayout) -> [Int] {
        let calendar = Calendar.current
        let isYear = { (day: Int) in
            day == 0 || !calendar.isDate(days[day].date, equalTo: days[day - 1].date, toGranularity: .year)
        }
        let ordered = months.filter(isYear).sorted() + months.filter { !isYear($0) }.sorted()
        var shown: [Int] = []
        for day in ordered where shown.allSatisfy({ abs(layout.y($0) - layout.y(day)) >= 13 }) {
            shown.append(day)
        }
        return shown
    }

    /// "Mar" inside a year; "2025" where a year starts, so "Jun 24" is never
    /// misread as a date.
    private func monthLabel(_ day: History.Day, days: [History.Day]) -> String {
        let calendar = Calendar.current
        let isYearStart = day.id == 0 || !calendar.isDate(day.date, equalTo: days[day.id - 1].date, toGranularity: .year)
        return isYearStart
            ? day.date.formatted(.dateTime.year())
            : day.date.formatted(.dateTime.month(.abbreviated))
    }

    private func label(for target: Int?, days: [History.Day]) -> String {
        guard let target else { return "Now" }
        let day = days[target]
        let sameYear = Calendar.current.isDate(day.date, equalTo: .now, toGranularity: .year)
        let date = sameYear
            ? day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        return day.edits > 1 ? "\(date) · \(day.edits) saves" : date
    }

    private var statusText: String {
        switch model.status {
        case .starting: "Opening…"
        case .local: "Saved in \(model.fileURL.deletingLastPathComponent().path). Add a git remote to sync."
        case .syncing: "Syncing…"
        case .synced(let date): "Synced \(date.formatted(date: .omitted, time: .shortened))"
        case .failed(let message): "Sync failed: \(message)"
        }
    }
}

private struct DatePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            )
            .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            .fixedSize()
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
