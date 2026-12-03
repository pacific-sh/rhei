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
