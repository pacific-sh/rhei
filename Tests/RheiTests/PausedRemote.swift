import Foundation
import RheiSync

/// Pauses once, between checking the remote and receiving its reply, so a
/// test can type, save or switch repositories at exactly that point.
actor PausedRemote: NoteRemote {
    let firstRequestArrived = AsyncStream<Void>.makeStream()
    let letFirstRequestThrough = AsyncStream<Void>.makeStream()

    private(set) var uploadedText: String?

    private let noteFromOtherDevice: String
    private var isFirstRequest = true
    private var refusesWrites = false

    init(noteFromOtherDevice: String = "base\nphone") {
        self.noteFromOtherDevice = noteFromOtherDevice
    }

    func refuseWrites() {
        refusesWrites = true
    }

    func head(ifNoneMatch etag: String?) async -> RemoteHead {
        if isFirstRequest {
            isFirstRequest = false
            firstRequestArrived.continuation.finish()

            for await _ in letFirstRequestThrough.stream {}
        }

        return etag == "next" ? .unchanged : .at(commit: "next", etag: "next")
    }

    func file(at commit: String) -> RemoteFile? {
        RemoteFile(text: noteFromOtherDevice, blob: "blob")
    }

    func texts(at commits: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: commits.map { ($0, noteFromOtherDevice) })
    }

    func commits(after commit: String?) -> [RemoteCommit] {
        [RemoteCommit(sha: "next", date: Date(timeIntervalSince1970: 0))]
    }

    func put(_ text: String, replacing blob: String?, date: Date) throws -> PushedCommit {
        if refusesWrites {
            throw URLError(.notConnectedToInternet)
        }

        uploadedText = text

        return PushedCommit(commit: "uploaded", blob: "upload", date: date)
    }
}
