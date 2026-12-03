import Foundation
@testable import RheiSync

/// GitHub in memory: one branch, one file.
actor FakeRemote: NoteRemote {
    struct Commit {
        let sha = UUID().uuidString
        let date: Date
        /// nil for a commit without the note, as in a repository with only a README.
        let text: String?
        var blob: String? { text.map(FakeRemote.blob) }
    }

    private(set) var commits: [Commit] = []
    private(set) var puts = 0
    private(set) var putAttempts = 0
    private var writeErrors: [any Error] = []
    private var sneakIn: String?

    init() {}
    init(text: String?) { commits = [Commit(date: .now, text: text)] }

    var text: String? { commits.last?.text }

    /// Another device pushes.
    func pushFromElsewhere(_ text: String) {
        commits.append(Commit(date: .now, text: text))
    }

    /// Another device pushes just before this one's next write lands.
    func setSneakIn(_ text: String) { sneakIn = text }

    /// The next writes fail with these, in order.
    func rejectNextWrites(_ errors: [any Error]) { writeErrors = errors }

    private static func blob(_ text: String) -> String { "b\(text.hashValue)" }

    // MARK: NoteRemote

    func head(ifNoneMatch etag: String?) async throws -> RemoteHead {
        guard let last = commits.last else { return .empty }
        return etag == last.sha ? .unchanged : .at(commit: last.sha, etag: last.sha)
    }

    func file(at commit: String) async throws -> RemoteFile? {
        commits.first { $0.sha == commit }?.text.map { RemoteFile(text: $0, blob: Self.blob($0)) }
    }

    func commits(after commit: String?) async throws -> [RemoteCommit] {
        let start = commit.flatMap { sha in commits.firstIndex { $0.sha == sha }.map { $0 + 1 } } ?? 0
        return commits[start...].filter { $0.text != nil }.map { RemoteCommit(sha: $0.sha, date: $0.date) }
    }

    func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit {
        putAttempts += 1
        if !writeErrors.isEmpty { throw writeErrors.removeFirst() }
        if let sneak = sneakIn {
            sneakIn = nil
            pushFromElsewhere(sneak)
        }
        guard blob == commits.last?.blob else { throw RemoteMoved() }
        puts += 1
        let commit = Commit(date: date, text: text)
        commits.append(commit)
        return PushedCommit(commit: commit.sha, blob: Self.blob(text), date: date)
    }
}
