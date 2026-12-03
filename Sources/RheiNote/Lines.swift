import Foundation

/// A line of the note is an item, known by its text: the same text in two
/// versions is the same item. That is how history tells when something was
/// written and when it was done.
enum Lines {
    static func split(_ text: String) -> [Substring] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    }

    static func identity(of line: some StringProtocol) -> String? {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let isBlank = trimmedLine.isEmpty

        return isBlank ? nil : trimmedLine
    }

    static func identities(in text: String) -> Set<String> {
        Set(split(text).compactMap(identity(of:)))
    }
}
