import Foundation

/// One saved state of the note.
public struct Version: Sendable, Hashable, Identifiable {
    public let id: String
    public let date: Date
    public let text: String

    public init(id: String, date: Date, text: String) {
        self.id = id
        self.date = date
        self.text = text
    }
}

/// Every saved version of the note, grouped by the day it was saved on.
///
/// Done items are deleted from the note, so the past is not further down
/// the page: it is in earlier versions. History answers "what did the note
/// look like then", "what was new that day", and "when did I write X".
public struct History: Sendable {
    public struct Day: Sendable, Identifiable, Hashable {
        /// Position in `days`, oldest first.
        public let id: Int
        /// Start of the day.
        public let date: Date
        /// Indices into `versions` saved on this day.
        public let versions: Range<Int>
        /// The last version of the day: the note as it stood that evening.
        public var last: Int { versions.upperBound - 1 }
        public var edits: Int { versions.count }
    }

    /// One line of a past version, marked against the note as it is now.
    public struct Line: Sendable, Identifiable, Hashable {
        public let id: Int
        public let text: String
        /// Blank separator line.
        public let isBlank: Bool
        /// Not in the note at the end of the previous day.
        public let isNew: Bool
        /// Not in the note any more: done, or dropped.
        public let isGone: Bool
    }

    /// A line that matches a search, wherever in time it lived.
    public struct Hit: Sendable, Identifiable, Hashable {
        public let text: String
        /// First and last version the line was in; nil if it was never saved.
        public let first: Int?
        public let last: Int?
        /// The line is in the note now.
        public let isCurrent: Bool
        public var id: String { text }
    }

    public static let empty = History(versions: [])

    /// Oldest first.
    public let versions: [Version]
    public let days: [Day]
    private let dayOfVersion: [Int]
    /// For every line ever saved: the first and last version it was in.
    private let spans: [String: ClosedRange<Int>]

    public init(versions unsorted: [Version], calendar: Calendar = .current) {
        // Merge commits can arrive out of order; keep equal dates stable.
        let versions = unsorted.enumerated()
            .sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
            .map(\.element)

        var days: [Day] = []
        var dayOfVersion: [Int] = []
        var spans: [String: ClosedRange<Int>] = [:]
        dayOfVersion.reserveCapacity(versions.count)

        var start = 0
        while start < versions.count {
            let date = calendar.startOfDay(for: versions[start].date)
            var end = start + 1
            while end < versions.count, calendar.startOfDay(for: versions[end].date) == date {
                end += 1
            }
            days.append(Day(id: days.count, date: date, versions: start..<end))
            dayOfVersion.append(contentsOf: repeatElement(days.count - 1, count: end - start))
            start = end
        }

        for (index, version) in versions.enumerated() {
            for key in Lines.keys(version.text) {
                let span = spans[key].map { $0.lowerBound...index } ?? index...index
                spans[key] = span
            }
        }

        self.versions = versions
        self.days = days
        self.dayOfVersion = dayOfVersion
        self.spans = spans
    }

    public func day(ofVersion index: Int) -> Int {
        dayOfVersion[index]
    }

    /// A past version's lines, each marked as new that day or gone since.
    public func lines(atVersion index: Int, current: String) -> [Line] {
        let day = day(ofVersion: index)
        let before = day > 0 ? Lines.keys(versions[days[day - 1].last].text) : []
        let now = Lines.keys(current)
        return Lines.split(versions[index].text).enumerated().map { offset, raw in
            let key = Lines.key(raw)
            return Line(
                id: offset,
                text: String(raw),
                isBlank: key == nil,
                isNew: key.map { !before.contains($0) } ?? false,
                isGone: key.map { !now.contains($0) } ?? false
            )
        }
    }

    /// Lines matching every word of the query, in the note now and in every
    /// version before. Lines in the note now come first, in note order; then
    /// lines that are gone, the most recently gone first.
    public func search(_ query: String, current: String, limit: Int = 80) -> [Hit] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        func matches(_ line: String) -> Bool {
            words.allSatisfy { line.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }

        var hits: [Hit] = []
        var seen: Set<String> = []
        for raw in Lines.split(current) {
            guard let key = Lines.key(raw), matches(key), seen.insert(key).inserted else { continue }
            let span = spans[key]
            hits.append(Hit(text: key, first: span?.lowerBound, last: span?.upperBound, isCurrent: true))
        }

        let gone = spans
            .filter { !seen.contains($0.key) && matches($0.key) }
            .sorted { ($0.value.upperBound, $0.key) > ($1.value.upperBound, $1.key) }
            .prefix(max(0, limit - hits.count))
        for (key, span) in gone {
            hits.append(Hit(text: key, first: span.lowerBound, last: span.upperBound, isCurrent: false))
        }
        return hits
    }

    /// The days on which these lines were first written.
    public func days(of hits: [Hit]) -> Set<Int> {
        Set(hits.compactMap { $0.first.map(day(ofVersion:)) })
    }

    /// The newest day whose evening note differs from `text`: one step back
    /// from now should always show something different.
    public func latestDay(differingFrom text: String) -> Int? {
        days.lastIndex { versions[$0.last].text != text }
    }
}
