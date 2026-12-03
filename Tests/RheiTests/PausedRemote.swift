import Foundation
import RheiSync

/// One pause between checking the remote and receiving its reply, so the test
/// can type, save or switch repositories at that exact point.
actor PausedRemote: NoteRemote {
    /// Finishes when the first request has arrived.
    let requested = AsyncStream<Void>.makeStream()
    /// Finish it to let the first request through.
    let resume = AsyncStream<Void>.makeStream()
    private var isFirstRequest = true
    private let incoming: String
    private(set) var uploaded: String?
    private var rejectsWrites = false

    init(incoming: String = "base\nphone") {
        self.incoming = incoming
    }

    func refuseWrites() { rejectsWrites = true }

    func head(ifNoneMatch etag: String?) async -> RemoteHead {
        if isFirstRequest {
            isFirstRequest = false
            requested.continuation.finish()
            for await _ in resume.stream {}
        }
        return etag == "next" ? .unchanged : .at(commit: "next", etag: "next")
    }

    func file(at commit: String) -> RemoteFile? {
        RemoteFile(text: incoming, blob: "blob")
    }

    func commits(after commit: String?) -> [RemoteCommit] {
        [RemoteCommit(sha: "next", date: Date(timeIntervalSince1970: 0))]
    }

    func put(_ text: String, replacing blob: String?, date: Date) throws -> PushedCommit {
        if rejectsWrites { throw URLError(.notConnectedToInternet) }
        uploaded = text
        return PushedCommit(commit: "uploaded", blob: "upload", date: date)
    }
}
