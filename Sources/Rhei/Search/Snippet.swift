import SwiftUI

/// A search result cut to fit a row. A long line starts near its first match,
/// so the match is in view, and everything that matched is marked.
///
/// Matching runs on the plain string and the marked text is built in pieces:
/// searching inside an AttributedString is far too slow for long lines.
struct Snippet {
    /// The part of the line the row shows.
    let text: Substring
    /// The line's beginning was left out.
    let isCut: Bool
    /// What matched in `text`, in order, without overlaps.
    let matches: [Range<String.Index>]

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    /// More characters than a row has room for.
    private static let length = 160

    init(line: String, query: String) {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)

        // A line whose first match is far in starts a word or two before it.
        var start = line.startIndex
        let first = words.compactMap { line.range(of: $0, options: Self.options)?.lowerBound }.min()
        if let first, line.distance(from: line.startIndex, to: first) > 24 {
            start = line.index(first, offsetBy: -12)
            if let space = line[start..<first].firstIndex(of: " ") { start = line.index(after: space) }
        }
        let end = line.index(start, offsetBy: Self.length, limitedBy: line.endIndex) ?? line.endIndex
        let text = line[start..<end]

        var found: [Range<String.Index>] = []
        for word in words {
            var from = text.startIndex
            while let match = text.range(of: word, options: Self.options, range: from..<text.endIndex) {
                found.append(match)
                from = match.upperBound
            }
        }
        var matches: [Range<String.Index>] = []
        for match in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if match.lowerBound >= matches.last?.upperBound ?? text.startIndex { matches.append(match) }
        }

        self.text = text
        self.isCut = start > line.startIndex
        self.matches = matches
    }

    var highlighted: AttributedString {
        var result = AttributedString(isCut ? "…" : "")
        var cursor = text.startIndex
        for match in matches {
            result += AttributedString(text[cursor..<match.lowerBound])
            var marked = AttributedString(text[match])
            marked.backgroundColor = Color.primary.opacity(0.16)
            result += marked
            cursor = match.upperBound
        }
        result += AttributedString(text[cursor...])
        return result
    }
}
