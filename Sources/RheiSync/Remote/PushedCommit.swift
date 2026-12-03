import Foundation

public struct PushedCommit: Sendable, Equatable {
    public let commit: String
    public let blob: String
    public let date: Date

    public init(commit: String, blob: String, date: Date) {
        self.commit = commit
        self.blob = blob
        self.date = date
    }
}
