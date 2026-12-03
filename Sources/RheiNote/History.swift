import Foundation

public struct History: Sendable {
    public struct Day: Sendable, Identifiable {
        public let date: Date
        public let lastVersion: Version

        public var id: Date { date }
    }

    public static let empty = History(versions: [])

    /// Oldest first, like `days`.
    public let versions: [Version]
    public let days: [Day]

    let versionSpanByLine: [String: ClosedRange<Int>]
    let searchableLines: [SearchableLine]

    struct SearchableLine: Sendable {
        let text: String
        let foldedBytes: [UInt8]
        let firstVersionIndex: Int
    }

    public init(versions unsortedVersions: [Version], calendar: Calendar = .current) {
        let versions = Self.sortedByDateKeepingOrderOfEqualDates(unsortedVersions)
        let versionSpanByLine = Self.versionSpanByLine(in: versions)

        self.versions = versions
        self.days = Self.days(of: versions, calendar: calendar)
        self.versionSpanByLine = versionSpanByLine
        self.searchableLines = Self.searchableLines(from: versionSpanByLine)
    }

    public func day(of version: Version) -> Day? {
        days.last { $0.date <= version.date }
    }

    static func foldedBytes(of text: String) -> [UInt8] {
        let ignoringCaseAccentsAndWidth: String.CompareOptions = [
            .caseInsensitive, .diacriticInsensitive, .widthInsensitive,
        ]

        return Array(text.folding(options: ignoringCaseAccentsAndWidth, locale: nil).utf8)
    }

    private static func sortedByDateKeepingOrderOfEqualDates(_ versions: [Version]) -> [Version] {
        versions.enumerated()
            .sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
            .map(\.element)
    }

    private static func days(of versions: [Version], calendar: Calendar) -> [Day] {
        var days: [Day] = []

        for version in versions {
            let startOfDay = calendar.startOfDay(for: version.date)
            let isSameDayAsPreviousVersion = days.last?.date == startOfDay

            if isSameDayAsPreviousVersion {
                days.removeLast()
            }

            days.append(Day(date: startOfDay, lastVersion: version))
        }

        return days
    }

    private static func versionSpanByLine(in versions: [Version]) -> [String: ClosedRange<Int>] {
        var spans: [String: ClosedRange<Int>] = [:]

        for (versionIndex, version) in versions.enumerated() {
            for line in Lines.identities(in: version.text) {
                let firstVersionIndex = spans[line]?.lowerBound ?? versionIndex

                spans[line] = firstVersionIndex...versionIndex
            }
        }

        return spans
    }

    private static func searchableLines(from spans: [String: ClosedRange<Int>]) -> [SearchableLine] {
        let mostRecentlySeenFirst = spans.sorted { ($0.value.upperBound, $0.key) > ($1.value.upperBound, $1.key) }

        return mostRecentlySeenFirst.map { line, span in
            SearchableLine(text: line, foldedBytes: foldedBytes(of: line), firstVersionIndex: span.lowerBound)
        }
    }
}
