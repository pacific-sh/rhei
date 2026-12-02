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
/// Done items are deleted from the note, so the past lives in versions.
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
    }

    /// A line that matches a search.
    public struct Hit: Sendable, Identifiable, Hashable {
        public let text: String
        /// The first version the line was in; nil if it was never saved.
        public let first: Int?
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

        var spans: [String: ClosedRange<Int>] = [:]
        for (index, version) in versions.enumerated() {
            for key in Lines.keys(version.text) {
                spans[key] = spans[key].map { $0.lowerBound...index } ?? index...index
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

    /// Lines matching every word of the query, in the note now and in every
    /// version before. Lines in the note now come first, in note order; then
    /// the rest, most recently seen first.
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
            hits.append(Hit(text: key, first: spans[key]?.lowerBound, isCurrent: true))
        }

        let past = spans
            .filter { !seen.contains($0.key) && matches($0.key) }
            .sorted { ($0.value.upperBound, $0.key) > ($1.value.upperBound, $1.key) }
            .prefix(max(0, limit - hits.count))
        for (key, span) in past {
            hits.append(Hit(text: key, first: span.lowerBound, isCurrent: false))
        }
        return hits
    }
}
