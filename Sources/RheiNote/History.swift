import Foundation

/// Every saved version of the note, by the day it was saved on, and every
/// line those versions ever held. Done items are deleted from the note, so
/// the past lives in versions.
public struct History: Sendable {
    public struct Day: Sendable, Identifiable {
        /// Start of the day.
        public let date: Date
        /// The last version of the day: the note as it stood that evening.
        public let last: Version
        public var id: Date { date }
    }

    public static let empty = History(versions: [])

    /// Oldest first.
    public let versions: [Version]
    /// Oldest first.
    public let days: [Day]
    /// For every line ever saved: the first and last version it was in.
    let spans: [String: ClosedRange<Int>]
    /// Every line ever saved, most recently seen first.
    let lines: [Line]

    struct Line: Sendable {
        let text: String
        /// Folded for search.
        let folded: [UInt8]
        /// The first version it was in.
        let first: Int
    }

    public init(versions unsorted: [Version], calendar: Calendar = .current) {
        // Merge commits can arrive out of order; keep equal dates stable.
        let versions = unsorted.enumerated()
            .sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
            .map(\.element)
        let spans = Self.spans(of: versions)

        self.versions = versions
        self.days = Self.days(of: versions, calendar: calendar)
        self.spans = spans
        self.lines = spans
            .sorted { ($0.value.upperBound, $0.key) > ($1.value.upperBound, $1.key) }
            .map { Line(text: $0.key, folded: Self.fold($0.key), first: $0.value.lowerBound) }
    }

    private static func days(of versions: [Version], calendar: Calendar) -> [Day] {
        var days: [Day] = []
        for version in versions {
            let date = calendar.startOfDay(for: version.date)
            if days.last?.date == date { days.removeLast() }
            days.append(Day(date: date, last: version))
        }
        return days
    }

    private static func spans(of versions: [Version]) -> [String: ClosedRange<Int>] {
        var spans: [String: ClosedRange<Int>] = [:]
        for (index, version) in versions.enumerated() {
            for key in Lines.keys(version.text) {
                spans[key] = (spans[key]?.lowerBound ?? index)...index
            }
        }
        return spans
    }

    /// The day `version` was saved on.
    public func day(of version: Version) -> Day? {
        days.last { $0.date <= version.date }
    }

    /// Case, accents and width are ignored in search.
    static func fold(_ text: String) -> [UInt8] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).utf8)
    }
}
