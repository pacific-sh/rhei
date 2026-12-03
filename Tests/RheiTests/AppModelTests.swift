import Foundation
import Testing
import RheiCore
@testable import Rhei

/// One pause between checking the remote and receiving its reply, so the test
/// can type, save or switch repositories at that exact point.
private actor PausedRemote: NoteRemote {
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

/// A suite is a class so that its folder is removed when a test ends.
@MainActor
final class AppModelTests {
    private let folder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))

    deinit {
        try? FileManager.default.removeItem(at: folder.root)
    }

    /// A model with the note "base", saved once and connected to `remote`.
    private func model(connectedTo remote: PausedRemote) async throws -> AppModel {
        try folder.prepare()
        try folder.writeNote("base")
        try folder.writeHistory([Version(id: "old", date: .now, text: "base")])
        var state = SyncState(repository: "old/notes", branch: "main")
        state.baseCommit = "old"
        state.baseText = "base"
        try folder.writeState(state)

        let model = AppModel(folder: folder)
        try await model.loadNote()
        model.restoreConnection(remote, state: state)
        return model
    }

    @Test("a save during a pull sends what was typed meanwhile, and stays on the past day")
    func saveDuringPull() async throws {
        let remote = PausedRemote()
        let model = try await model(connectedTo: remote)
        let pull = Task { await model.pull() }
        for await _ in remote.requested.stream {}

        model.edited("base\nmac")
        model.show(model.history.versions[0])
        let first = model.saveNow()
        let second = model.saveNow()
        #expect(first == second)
        remote.resume.continuation.finish()
        await pull.value
        try await second.value

        let sent = await remote.uploaded
        #expect(sent == "base\nmac\nphone")
        #expect(try folder.readNote() == sent)
        #expect(try folder.readState()?.baseText == sent)
        #expect(model.past?.id == "old")
    }

    @Test("a repository switch stops when the outgoing note can't be sent")
    func failedOutgoingSaveStopsSwitch() async throws {
        let remote = PausedRemote(incoming: "base")
        remote.resume.continuation.finish()
        await remote.refuseWrites()
        let model = try await model(connectedTo: remote)
        model.edited("unsent")

        await #expect(throws: URLError.self) {
            try await model.changeRepository {
                Issue.record("The destination was opened after the outgoing write failed")
                throw CancellationError()
            }
        }
        #expect(model.repository == "old/notes")
        #expect(model.text == "unsent")
        #expect(try folder.readNote() == "unsent")
        #expect(!model.isChangingRepository)
    }

    @Test("signing out waits for the pull that is under way")
    func signOutWaitsForPull() async throws {
        let remote = PausedRemote()
        let model = try await model(connectedTo: remote)
        let pull = Task { await model.pull() }
        for await _ in remote.requested.stream {}

        let logOut = Task { try await model.logOut() }
        remote.resume.continuation.finish()
        try await logOut.value
        await pull.value

        #expect(model.repository == nil)
        #expect(try folder.readState() == nil)
        #expect(model.text == "base\nphone")
    }

    @Test("a version that could not be written is saved by the next save")
    func failedHistoryWriteIsRetried() async throws {
        let model = AppModel(folder: folder)
        try await model.loadNote()
        model.edited("draft")

        // A folder where the history file should be makes the write fail.
        let history = folder.root.appending(path: ".rhei/history.json")
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: false)
        await #expect(throws: (any Error).self) { try await model.saveNow().value }
        #expect(model.history.versions.isEmpty)
        #expect(model.errorMessage != nil)

        try FileManager.default.removeItem(at: history)
        try await model.saveNow().value
        #expect(try folder.readHistory().map(\.text) == ["draft"])
        #expect(model.history.versions.map(\.text) == ["draft"])
        #expect(model.errorMessage == nil)
    }
}
