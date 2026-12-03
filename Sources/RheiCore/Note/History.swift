import Foundation

/// One saved state of the note.
public struct Version: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let date: Date
    public let text: String

    public init(id: String, date: Date, text: String) {
        self.id = id
        self.date = date
        self.text = text
    }
}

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

    /// A line that matches a search.
    public struct Hit: Sendable, Identifiable {
        public let text: String
        /// The first version the line was in; nil if it was never saved.
        public let first: Version?
        /// The line is in the note now.
        public let isCurrent: Bool
        public var id: String { text }
    }

    public static let empty = History(versions: [])

    /// Oldest first.
    public let versions: [Version]
    /// Oldest first.
    public let days: [Day]
    /// For every line ever saved: the first and last version it was in.
    private let spans: [String: ClosedRange<Int>]
    /// Every line ever saved, most recently seen first.
    private let lines: [Line]

    private struct Line: Sendable {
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

    // MARK: Search

    /// Lines matching every word of the query, in the note now and in every
    /// version before. Lines in the note now come first, in note order; then
    /// the rest, most recently seen first. Case and accents are ignored.
    public func search(_ query: String, current: String, limit: Int = 80) -> [Hit] {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.fold(String($0)) }
        guard !words.isEmpty else { return [] }
        func matches(_ folded: [UInt8]) -> Bool {
            words.allSatisfy { Self.contains(folded, $0) }
        }

        var hits: [Hit] = []
        var seen: Set<String> = []
        for raw in Lines.split(current) {
            guard let key = Lines.key(raw), matches(Self.fold(key)), seen.insert(key).inserted else { continue }
            hits.append(Hit(text: key, first: spans[key].map { versions[$0.lowerBound] }, isCurrent: true))
        }
        for line in lines {
            guard hits.count < limit else { break }
            guard !seen.contains(line.text), matches(line.folded) else { continue }
            hits.append(Hit(text: line.text, first: versions[line.first], isCurrent: false))
        }
        return hits
    }

    private static func fold(_ text: String) -> [UInt8] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).utf8)
    }

    /// Bytes rather than strings: a keystroke searches every line ever saved.
    private static func contains(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        guard !needle.isEmpty else { return true }
        guard haystack.count >= needle.count else { return false }
        return haystack.withUnsafeBytes { h in
            needle.withUnsafeBytes { n in
                memmem(h.baseAddress, h.count, n.baseAddress, n.count) != nil
            }
        }
    }
}
