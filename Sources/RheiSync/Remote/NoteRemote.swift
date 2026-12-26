import Foundation

/// The repository as sync sees it: one file on one branch.
public protocol NoteRemote: Sendable {
    /// `.unchanged` when the branch still matches `etag`.
    func head(ifNoneMatch etag: String?) async throws -> RemoteHead

    /// nil when the commit has no note.
    func file(at commit: String) async throws -> RemoteFile?

    /// The note's text by commit, leaving out commits without the note.
    func texts(at commits: [String]) async throws -> [String: String]

    /// Oldest first. Every commit of the note when `commit` is nil.
    func commits(after commit: String?) async throws -> [RemoteCommit]

    /// Throws `RemoteMoved` when the note on the branch is no longer `blob`.
    func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit
}
