import Foundation
import Testing
@testable import RheiCore

struct SyncRegressionTests {
    private let folder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    private func syncer(_ remote: FakeRemote, named name: String = "test/notes") -> Syncer {
        Syncer(folder: folder, remote: remote, state: SyncState(repository: name, branch: "main"))
    }

    @Test func retryAfterFailedUploadPreservesIncomingEdit() async throws {
        try folder.prepare()
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = FakeRemote(text: "base")
        let device = syncer(remote)
        _ = try await device.connect(localText: "base")
        let editor = "base\nmac"
        await remote.pushFromElsewhere("base\nphone")
        await remote.rejectNextWrites([URLError(.networkConnectionLost)])
        do {
            _ = try await device.push(localText: editor)
            Issue.record("Expected the simulated network error")
        } catch is URLError {}
        let checkpoint = try #require(try folder.loadState())
        #expect(checkpoint.baseText == "base")
        let relaunched = Syncer(folder: folder, remote: remote, state: checkpoint)
        _ = try await relaunched.push(localText: editor)
        let uploaded = await remote.text
        #expect(uploaded == "base\nmac\nphone")
    }

    @Test func reconnectToKnownRepositoryRestoresItsNote() async throws {
        try folder.prepare()
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let a = FakeRemote(text: "personal")
        let b = FakeRemote(text: "work")
        let first = try await syncer(a, named: "test/personal").connect(localText: "welcome")
        let second = try await syncer(b, named: "test/work").connect(localText: first.text)
        let back = syncer(a, named: "test/personal")
        let result = try await back.connect(localText: second.text)
        _ = try await back.push(localText: result.text)
        let uploaded = await a.text
        #expect(uploaded == "personal")
    }

    @Test func connectToREADMEOnlyRepositoryKeepsDraft() async throws {
        try folder.prepare()
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = FakeRemote(text: nil)
        let device = syncer(remote)
        let result = try await device.connect(localText: "unsaved draft")
        _ = try await device.push(localText: result.text)
        #expect(result.text == "unsaved draft")
        let uploaded = await remote.text
        #expect(uploaded == "unsaved draft")
    }

    @Test func emptyRemoteFileIsAnIntentionalEmptyNote() async throws {
        try folder.prepare()
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = FakeRemote(text: "")
        let result = try await syncer(remote).connect(localText: "local")
        #expect(result.text.isEmpty)
        #expect(await remote.puts == 0)
    }

    @Test func preserveDraftAfterExplicitGitImport() async throws {
        try folder.prepare()
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = FakeRemote(text: "imported")
        let commit = try #require(await remote.commits.last?.sha)
        await remote.pushFromElsewhere("imported\nphone")
        let result = try await syncer(remote).connect(localText: "imported\nmac", importedCommit: commit)
        #expect(result.text == "imported\nmac\nphone")
    }

    @Test func stopAfterSecondConflict() async throws {
        try folder.prepare()
        defer { try? FileManager.default.removeItem(at: folder.root) }
        let remote = FakeRemote(text: "base")
        let device = syncer(remote)
        _ = try await device.connect(localText: "")
        await remote.rejectNextWrites([RemoteMoved(), RemoteMoved()])
        await #expect(throws: RemoteMoved.self) { try await device.push(localText: "new") }
        #expect(await remote.putAttempts == 2)
        #expect(try folder.loadState()?.baseText == "base")
    }
}
