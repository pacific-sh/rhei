import SwiftUI

/// Matching runs on the plain string and the highlighted text is built in
/// pieces: searching inside an AttributedString is far too slow for long lines.
struct Snippet {
    private static let ignoringCaseAndAccents: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    private static let longestShownLine = 160
    private static let farthestMatchShownFromStart = 24
    private static let contextBeforeFirstMatch = 12

    let text: Substring
    let isCutAtStart: Bool
    let matches: [Range<String.Index>]

    init(line: String, query: String) {
        let queryWords = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let start = Self.start(of: line, showingFirstMatchOf: queryWords)
        let end = line.index(start, offsetBy: Self.longestShownLine, limitedBy: line.endIndex) ?? line.endIndex
        let shownText = line[start..<end]

        text = shownText
        isCutAtStart = start > line.startIndex
        matches = Self.matchesWithoutOverlaps(of: queryWords, in: shownText)
    }

    var highlighted: AttributedString {
        var highlightedText = AttributedString(isCutAtStart ? "…" : "")
        var plainStart = text.startIndex

        for match in matches {
            var highlightedMatch = AttributedString(text[match])
            highlightedMatch.backgroundColor = Color.primary.opacity(0.16)

            highlightedText += AttributedString(text[plainStart..<match.lowerBound])
            highlightedText += highlightedMatch
            plainStart = match.upperBound
        }

        highlightedText += AttributedString(text[plainStart...])

        return highlightedText
    }

    private static func start(of line: String, showingFirstMatchOf queryWords: [String]) -> String.Index {
        let firstMatch = queryWords
            .compactMap { line.range(of: $0, options: ignoringCaseAndAccents)?.lowerBound }
            .min()

        guard let firstMatch,
              line.distance(from: line.startIndex, to: firstMatch) > farthestMatchShownFromStart
        else { return line.startIndex }

        let contextStart = line.index(firstMatch, offsetBy: -contextBeforeFirstMatch)

        if let spaceBeforeWord = line[contextStart..<firstMatch].firstIndex(of: " ") {
            return line.index(after: spaceBeforeWord)
        }

        return contextStart
    }

    private static func matchesWithoutOverlaps(of queryWords: [String], in text: Substring) -> [Range<String.Index>] {
        var everyMatch: [Range<String.Index>] = []

        for word in queryWords {
            var searchStart = text.startIndex

            while let match = nextMatch(of: word, in: text, from: searchStart) {
                everyMatch.append(match)
                searchStart = match.upperBound
            }
        }

        var matchesWithoutOverlaps: [Range<String.Index>] = []

        for match in everyMatch.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let endOfPreviousMatch = matchesWithoutOverlaps.last?.upperBound ?? text.startIndex

            if match.lowerBound >= endOfPreviousMatch {
                matchesWithoutOverlaps.append(match)
            }
        }

        return matchesWithoutOverlaps
    }

    private static func nextMatch(
        of word: String, in text: Substring, from searchStart: String.Index
    ) -> Range<String.Index>? {
        text.range(of: word, options: ignoringCaseAndAccents, range: searchStart..<text.endIndex)
    }
}
