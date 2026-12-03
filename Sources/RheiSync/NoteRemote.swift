import Foundation

/// The repository as sync sees it: one file on one branch.
public protocol NoteRemote: Sendable {
    /// Where the branch points; `.unchanged` when it still matches `etag`.
    func head(ifNoneMatch etag: String?) async throws -> RemoteHead
    /// The note at a commit; nil when the commit has no note.
    func file(at commit: String) async throws -> RemoteFile?
    /// Commits that changed the note after `commit` (all when nil), oldest first.
    func commits(after commit: String?) async throws -> [RemoteCommit]
    /// Commits `text` as the note on the branch. Throws `RemoteMoved` when the
    /// note there is no longer `blob`.
    func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit
}

public enum RemoteHead: Sendable, Equatable {
    case empty
    case unchanged
    case at(commit: String, etag: String?)
}

public struct RemoteFile: Sendable, Equatable {
    public let text: String
    public let blob: String
    public init(text: String, blob: String) {
        self.text = text
        self.blob = blob
    }
}

public struct RemoteCommit: Sendable, Equatable {
    public let sha: String
    public let date: Date
    public init(sha: String, date: Date) {
        self.sha = sha
        self.date = date
    }
}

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

/// Another device pushed in between; pull and try again.
public struct RemoteMoved: LocalizedError {
    public init() {}
    public var errorDescription: String? {
        "The remote note changed during sync. Save again to merge the latest edits."
    }
}
