import Foundation

extension History {
    public struct Hit: Sendable, Identifiable {
        public let text: String
        public let firstVersion: Version?
        public let isInCurrentNote: Bool

        public var id: String { text }
    }

    public func search(_ query: String, currentNote: String, limit: Int = 80) -> [Hit] {
        let queryWords = query.split(whereSeparator: \.isWhitespace).map { Self.foldedBytes(of: String($0)) }

        guard !queryWords.isEmpty else { return [] }

        func matchesEveryWord(_ lineBytes: [UInt8]) -> Bool {
            queryWords.allSatisfy { Self.contains($0, in: lineBytes) }
        }

        var hits: [Hit] = []
        var linesAlreadyFound: Set<String> = []

        for rawLine in Lines.split(currentNote) {
            guard let line = Lines.identity(of: rawLine),
                  matchesEveryWord(Self.foldedBytes(of: line)),
                  linesAlreadyFound.insert(line).inserted
            else { continue }

            let firstVersion = versionSpanByLine[line].map { versions[$0.lowerBound] }

            hits.append(Hit(text: line, firstVersion: firstVersion, isInCurrentNote: true))
        }

        for line in searchableLines {
            guard hits.count < limit else { break }
            guard !linesAlreadyFound.contains(line.text), matchesEveryWord(line.foldedBytes) else { continue }

            let firstVersion = versions[line.firstVersionIndex]

            hits.append(Hit(text: line.text, firstVersion: firstVersion, isInCurrentNote: false))
        }

        return hits
    }

    /// Bytes, not strings: every keystroke searches every line ever saved.
    private static func contains(_ needle: [UInt8], in haystack: [UInt8]) -> Bool {
        guard !needle.isEmpty else { return true }
        guard haystack.count >= needle.count else { return false }

        return haystack.withUnsafeBytes { haystackBytes in
            needle.withUnsafeBytes { needleBytes in
                let match = memmem(
                    haystackBytes.baseAddress, haystackBytes.count, needleBytes.baseAddress, needleBytes.count
                )

                return match != nil
            }
        }
    }
}
