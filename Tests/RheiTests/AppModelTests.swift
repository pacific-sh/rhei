import Foundation
import Testing
import RheiCore
@testable import Rhei

/// One pause between checking the remote and receiving its reply, so the test
/// can type, save or switch repositories at that exact point.
private actor PausedRemote: NoteRemote {
    let requested = AsyncStream<Void>.makeStream()
    let resume = AsyncStream<Void>.makeStream()
    var firstRequest = true
    let incoming: String
    var uploaded: String?
    var rejectWrites = false

    init(incoming: String = "base\nphone") { self.incoming = incoming }

    func head(ifNoneMatch etag: String?) async -> RemoteHead {
        if firstRequest {
            firstRequest = false
            requested.continuation.finish()
            for await _ in resume.stream {}
        }
        return etag == "next" ? .unchanged : .at(commit: "next", etag: "next")
    }

    func file(at commit: String) -> RemoteFile? { RemoteFile(text: incoming, blob: "blob") }

    func commits(after commit: String?) -> [RemoteCommit] {
        [RemoteCommit(sha: "next", date: Date(timeIntervalSince1970: 0))]
    }

    func put(_ text: String, replacing blob: String?, date: Date) throws -> PushedCommit {
        if rejectWrites { throw URLError(.notConnectedToInternet) }
        uploaded = text
        return PushedCommit(commit: "uploaded", blob: "upload", date: date)
    }

    func refuseWrites() { rejectWrites = true }
}

@MainActor
struct AppModelTests {
    private let folder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))

    private func open(_ remote: PausedRemote) async throws -> AppModel {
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

    @Test func saveDuringPullIncludesTypingAndKeepsSelection() async throws {
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = PausedRemote()
        let model = try await open(remote)
        let pull = Task { await model.pull() }
        for await _ in remote.requested.stream {}
        model.edited("base\nmac")
        model.show(version: 0)
        let first = model.saveNow()
        let second = model.saveNow()
        #expect(first == second)
        remote.resume.continuation.finish()
        await pull.value
        try await second.value
        let sent = await remote.uploaded
        #expect(sent == "base\nmac\nphone")
        #expect(try folder.readNote() == sent)
        #expect(try folder.loadState()?.baseText == sent)
        let selected = try #require(model.viewing)
        #expect(model.history.versions[selected].id == "old")
    }

    @Test func failedOutgoingSaveAbortsSwitch() async throws {
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = PausedRemote(incoming: "base")
        remote.resume.continuation.finish()
        await remote.refuseWrites()
        let model = try await open(remote)
        model.edited("unsent")
        await #expect(throws: URLError.self) {
            try await model.changeRepository {
                Issue.record("The destination was opened after the outgoing write failed")
                throw CancellationError()
            }
        }
        #expect(model.remote == "old/notes")
        #expect(model.text == "unsent")
        #expect(try folder.readNote() == "unsent")
        #expect(!model.isChangingRepository)
    }

    @Test func signingOutWaitsForTheActivePull() async throws {
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = PausedRemote()
        let model = try await open(remote)
        let pull = Task { await model.pull() }
        for await _ in remote.requested.stream {}
        let logout = Task { try await model.logOut() }
        remote.resume.continuation.finish()
        try await logout.value
        await pull.value
        #expect(model.remote == nil)
        #expect(try folder.loadState() == nil)
        #expect(model.text == "base\nphone")
    }

    @Test func failedLocalHistoryWriteCanBeRetried() async throws {
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let model = AppModel(folder: folder)
        try await model.loadNote()
        model.edited("draft")
        let path = folder.root.appending(path: ".rhei/history.json")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
        await #expect(throws: (any Error).self) { try await model.saveNow().value }
        #expect(model.history.versions.isEmpty)
        guard case .failed = model.status else { Issue.record("Expected save error"); return }
        try FileManager.default.removeItem(at: path)
        try await model.saveNow().value
        #expect(try folder.readHistory().map(\.text) == ["draft"])
        #expect(model.history.versions.map(\.text) == ["draft"])
    }
}
