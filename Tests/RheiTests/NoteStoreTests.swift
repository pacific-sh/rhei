import Foundation
import RheiNote
import RheiSync
import Testing
@testable import Rhei

/// A class, so that the folder is removed when a test ends.
@MainActor
final class NoteStoreTests {
    private let folder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))

    deinit {
        try? FileManager.default.removeItem(at: folder.root)
    }

    /// The note is "base", saved once and agreed with the repository.
    private func noteAndStore(connectedTo remote: PausedRemote) async throws -> (note: Note, store: NoteStore) {
        var state = SyncState(repository: "old/notes", branch: "main")
        state.baseCommit = "old"
        state.baseText = "base"

        try folder.createIfMissing()
        try folder.writeNote("base")
        try folder.writeHistory([Version(id: "old", date: .now, text: "base")])
        try folder.writeState(state)

        let note = Note(folder: folder)
        try await note.load()

        let store = NoteStore(note: note)
        store.restoreConnection(remote, state: state)

        return (note, store)
    }

    @Test("a save during a pull sends what was typed meanwhile")
    func saveDuringPull() async throws {
        let remote = PausedRemote()
        let (_, store) = try await noteAndStore(connectedTo: remote)
        let pull = Task { await store.pullRemoteChanges() }

        for await _ in remote.firstRequestArrived.stream {}

        store.noteChanged(to: "base\nmac")
        let firstSave = store.saveNow()
        let secondSave = store.saveNow()
        remote.letFirstRequestThrough.continuation.finish()
        await pull.value
        try await secondSave.value

        let uploadedText = await remote.uploadedText

        #expect(firstSave == secondSave)
        #expect(uploadedText == "base\nmac\nphone")
        #expect(try folder.readNote() == uploadedText)
        #expect(try folder.readState()?.baseText == uploadedText)
    }

    @Test("a repository switch stops when the outgoing note can't be sent")
    func failedOutgoingSaveStopsSwitch() async throws {
        let remote = PausedRemote(noteFromOtherDevice: "base")
        remote.letFirstRequestThrough.continuation.finish()
        await remote.refuseWrites()
        let (note, store) = try await noteAndStore(connectedTo: remote)
        store.noteChanged(to: "unsent")

        await #expect(throws: URLError.self) {
            try await store.switchRepository {
                Issue.record("The destination was opened after the outgoing write failed")

                throw CancellationError()
            }
        }

        #expect(store.connectedRepository == "old/notes")
        #expect(note.text == "unsent")
        #expect(try folder.readNote() == "unsent")
        #expect(!store.isChangingRepository)
    }

    @Test("signing out waits for the pull that is under way")
    func signOutWaitsForPull() async throws {
        let remote = PausedRemote()
        let (note, store) = try await noteAndStore(connectedTo: remote)
        let pull = Task { await store.pullRemoteChanges() }

        for await _ in remote.firstRequestArrived.stream {}

        let logOut = Task { try await store.logOut() }
        remote.letFirstRequestThrough.continuation.finish()
        try await logOut.value
        await pull.value

        #expect(store.connectedRepository == nil)
        #expect(try folder.readState() == nil)
        #expect(note.text == "base\nphone")
    }

    @Test("a version that could not be written is saved by the next save")
    func failedHistoryWriteIsRetried() async throws {
        let note = Note(folder: folder)
        try await note.load()
        let store = NoteStore(note: note)
        store.noteChanged(to: "draft")
        let directoryInPlaceOfHistoryFile = folder.root.appending(path: ".rhei/history.json")
        try FileManager.default.createDirectory(at: directoryInPlaceOfHistoryFile, withIntermediateDirectories: false)

        await #expect(throws: (any Error).self) {
            try await store.saveNow().value
        }

        let versionsAfterFailedSave = note.history.versions
        let errorAfterFailedSave = store.errorMessage
        try FileManager.default.removeItem(at: directoryInPlaceOfHistoryFile)
        try await store.saveNow().value

        #expect(versionsAfterFailedSave.isEmpty)
        #expect(errorAfterFailedSave != nil)
        #expect(try folder.readHistory().map(\.text) == ["draft"])
        #expect(note.history.versions.map(\.text) == ["draft"])
        #expect(store.errorMessage == nil)
    }
}
