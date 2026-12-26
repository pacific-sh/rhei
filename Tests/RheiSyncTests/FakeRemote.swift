import Foundation
@testable import RheiSync

/// GitHub in memory: one branch, one file.
actor FakeRemote {
    struct Commit {
        let sha = UUID().uuidString
        let date: Date
        /// nil for a commit without the note, as in a repository with only a README.
        let text: String?

        var blob: String? { text.map(FakeRemote.blob) }
    }

    var commits: [Commit] = []
    var successfulPuts = 0
    var putAttempts = 0

    var errorsForNextPuts: [any Error] = []
    var textPushedElsewhereBeforeNextPut: String?

    var text: String? { commits.last?.text }

    init() {}

    init(text: String?) {
        commits = [Commit(date: .now, text: text)]
    }

    func pushFromElsewhere(_ text: String) {
        commits.append(Commit(date: .now, text: text))
    }

    func pushFromElsewhereBeforeNextPut(_ text: String) {
        textPushedElsewhereBeforeNextPut = text
    }

    func failNextPuts(with errors: [any Error]) {
        errorsForNextPuts = errors
    }

    static func blob(_ text: String) -> String {
        "b\(text.hashValue)"
    }
}

extension FakeRemote: NoteRemote {
    func head(ifNoneMatch etag: String?) async throws -> RemoteHead {
        guard let headCommit = commits.last else { return .empty }

        return etag == headCommit.sha ? .unchanged : .at(commit: headCommit.sha, etag: headCommit.sha)
    }

    func file(at commit: String) async throws -> RemoteFile? {
        let text = commits.first { $0.sha == commit }?.text

        return text.map { RemoteFile(text: $0, blob: Self.blob($0)) }
    }

    func texts(at requestedCommits: [String]) async throws -> [String: String] {
        var texts: [String: String] = [:]

        for commit in commits where requestedCommits.contains(commit.sha) {
            texts[commit.sha] = commit.text
        }

        return texts
    }

    func commits(after knownCommit: String?) async throws -> [RemoteCommit] {
        let firstUnknown = knownCommit
            .flatMap { known in commits.firstIndex { $0.sha == known } }
            .map { $0 + 1 } ?? 0

        return commits[firstUnknown...]
            .filter { $0.text != nil }
            .map { RemoteCommit(sha: $0.sha, date: $0.date) }
    }

    func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit {
        putAttempts += 1

        if !errorsForNextPuts.isEmpty {
            throw errorsForNextPuts.removeFirst()
        }

        if let textFromElsewhere = textPushedElsewhereBeforeNextPut {
            textPushedElsewhereBeforeNextPut = nil
            pushFromElsewhere(textFromElsewhere)
        }

        guard blob == commits.last?.blob else { throw RemoteMoved() }

        let commit = Commit(date: date, text: text)
        commits.append(commit)
        successfulPuts += 1

        return PushedCommit(commit: commit.sha, blob: Self.blob(text), date: date)
    }
}
