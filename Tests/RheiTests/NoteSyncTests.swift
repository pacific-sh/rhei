import Foundation
import RheiGitHub
import RheiNote
import RheiSync
import Testing
@testable import Rhei

/// A class, so that the folder is removed when a test ends.
@MainActor
final class NoteSyncTests {
    private let folder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))

    deinit {
        try? FileManager.default.removeItem(at: folder.root)
    }

    /// The note is "base", saved once and agreed with the repository.
    private func noteAndSync(connectedTo remote: any NoteRemote) async throws -> (note: Note, sync: NoteSync) {
        var checkpoint = Checkpoint(repository: "old/notes", branch: "main")
        checkpoint.baseCommit = "old"
        checkpoint.baseText = "base"

        try folder.createIfMissing()
        try folder.writeNote("base")
        try folder.writeHistory([Version(id: "old", date: .now, text: "base")])
        try folder.writeCheckpoint(checkpoint)

        let note = Note(folder: folder)
        try await note.load()

        let sync = NoteSync(note: note)
        sync.restoreConnection(to: remote, at: checkpoint)

        return (note, sync)
    }

    @Test("a save during a pull sends what was typed meanwhile")
    func saveDuringPull() async throws {
        let remote = PausedRemote()
        let (_, sync) = try await noteAndSync(connectedTo: remote)
        let pull = Task { await sync.pullRemoteChanges() }

        for await _ in remote.firstRequestArrived.stream {}

        sync.noteChanged(to: "base\nmac")
        let firstSave = sync.saveNow()
        let secondSave = sync.saveNow()
        remote.letFirstRequestThrough.continuation.finish()
        await pull.value
        try await secondSave.value

        let uploadedText = await remote.uploadedText

        #expect(firstSave == secondSave)
        #expect(uploadedText == "base\nmac\nphone")
        #expect(try folder.readNote() == uploadedText)
        #expect(try folder.readCheckpoint()?.baseText == uploadedText)
    }

    @Test("a repository switch stops when the outgoing note can't be sent")
    func failedOutgoingSaveStopsSwitch() async throws {
        let remote = PausedRemote(noteFromOtherDevice: "base")
        remote.letFirstRequestThrough.continuation.finish()
        await remote.refuseWrites()
        let (note, sync) = try await noteAndSync(connectedTo: remote)
        sync.noteChanged(to: "unsent")

        await #expect(throws: URLError.self) {
            try await sync.switchRepository {
                Issue.record("The repository was chosen after the outgoing write failed")

                throw CancellationError()
            }
        }

        #expect(sync.connectedRepository == "old/notes")
        #expect(note.text == "unsent")
        #expect(try folder.readNote() == "unsent")
        #expect(!sync.isChangingRepository)
    }

    @Test("signing out waits for the pull that is under way")
    func signOutWaitsForPull() async throws {
        let remote = PausedRemote()
        let (note, sync) = try await noteAndSync(connectedTo: remote)
        let pull = Task { await sync.pullRemoteChanges() }

        for await _ in remote.firstRequestArrived.stream {}

        let logOut = Task { try await sync.logOut() }
        remote.letFirstRequestThrough.continuation.finish()
        try await logOut.value
        await pull.value

        #expect(sync.connectedRepository == nil)
        #expect(try folder.readCheckpoint()?.baseText == "base\nphone")
        #expect(note.text == "base\nphone")
    }

    @Test("a revoked login disconnects, and keeps the checkpoint and the typing")
    func revokedLoginKeepsCheckpoint() async throws {
        let (note, sync) = try await noteAndSync(connectedTo: RevokedLoginRemote())
        sync.noteChanged(to: "base\ntyped")

        await #expect(throws: (any Error).self) {
            try await sync.saveNow().value
        }

        #expect(sync.connectedRepository == nil)
        #expect(sync.errorMessage == GitHubError.loginRevoked.localizedDescription)
        #expect(try folder.readCheckpoint()?.baseText == "base")
        #expect(note.text == "base\ntyped")
        #expect(try folder.readNote() == "base\ntyped")
    }

    @Test("a version that could not be written is saved by the next save")
    func failedHistoryWriteIsRetried() async throws {
        let note = Note(folder: folder)
        try await note.load()
        let sync = NoteSync(note: note)
        sync.noteChanged(to: "draft")
        let directoryInPlaceOfHistoryFile = folder.root.appending(path: ".rhei/history.json")
        try FileManager.default.createDirectory(at: directoryInPlaceOfHistoryFile, withIntermediateDirectories: false)

        await #expect(throws: (any Error).self) {
            try await sync.saveNow().value
        }

        let versionsAfterFailedSave = note.history.versions
        let errorAfterFailedSave = sync.errorMessage
        try FileManager.default.removeItem(at: directoryInPlaceOfHistoryFile)
        try await sync.saveNow().value

        #expect(versionsAfterFailedSave.isEmpty)
        #expect(errorAfterFailedSave != nil)
        #expect(try folder.readHistory().map(\.text) == ["draft"])
        #expect(note.history.versions.map(\.text) == ["draft"])
        #expect(sync.errorMessage == nil)
    }
}
