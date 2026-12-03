import Foundation

public struct RemoteCommit: Sendable, Equatable {
    public let sha: String
    public let date: Date

    public init(sha: String, date: Date) {
        self.sha = sha
        self.date = date
    }
}
