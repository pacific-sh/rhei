import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// One saved state of the note.
public struct Version: Codable, Sendable, Hashable, Identifiable {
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
    /// Every line ever saved, folded for search, most recently seen first.
    private let index: [Indexed]

    private struct Indexed: Sendable {
        let text: String
        let folded: [UInt8]
        let span: ClosedRange<Int>
    }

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
        self.index = spans
            .sorted { ($0.value.upperBound, $0.key) > ($1.value.upperBound, $1.key) }
            .map { Indexed(text: $0.key, folded: Self.fold($0.key), span: $0.value) }
    }

    public func day(ofVersion index: Int) -> Int {
        dayOfVersion[index]
    }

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
            hits.append(Hit(text: key, first: spans[key]?.lowerBound, isCurrent: true))
        }
        for entry in index where hits.count < limit {
            guard !seen.contains(entry.text), matches(entry.folded) else { continue }
            hits.append(Hit(text: entry.text, first: entry.span.lowerBound, isCurrent: false))
        }
        return hits
    }

    private static func fold(_ text: String) -> [UInt8] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).utf8)
    }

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
