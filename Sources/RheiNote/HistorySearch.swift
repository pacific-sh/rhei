import Foundation

extension History {
    /// A line that matches a search.
    public struct Hit: Sendable, Identifiable {
        public let text: String
        /// The first version the line was in; nil if it was never saved.
        public let first: Version?
        /// The line is in the note now.
        public let isCurrent: Bool
        public var id: String { text }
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
            hits.append(Hit(text: key, first: spans[key].map { versions[$0.lowerBound] }, isCurrent: true))
        }
        for line in lines {
            guard hits.count < limit else { break }
            guard !seen.contains(line.text), matches(line.folded) else { continue }
            hits.append(Hit(text: line.text, first: versions[line.first], isCurrent: false))
        }
        return hits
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
