import Foundation

/// A note is plain text, and a line is an item. The same text in two
/// versions of the note is the same item; that is how history knows when
/// something was written and when it was done (deleted).
public enum Lines {
    /// The line's identity: its text without surrounding whitespace.
    /// Blank lines have none.
    public static func key<S: StringProtocol>(_ line: S) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Every line, blank ones included, in order.
    public static func split(_ text: String) -> [Substring] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    }

    /// The identities of every non-blank line.
    public static func keys(_ text: String) -> Set<String> {
        Set(split(text).compactMap(key))
    }
}
