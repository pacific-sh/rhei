import Foundation
import RheiNote
import RheiSync
import Testing
@testable import Rhei

/// A class, so that the folder is removed when a test ends.
@MainActor
final class AppModelTests {
    private let folder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))

    deinit {
        try? FileManager.default.removeItem(at: folder.root)
    }

    /// The note is "base", saved once and agreed with the repository.
    private func model(connectedTo remote: PausedRemote) async throws -> AppModel {
        var state = SyncState(repository: "old/notes", branch: "main")
        state.baseCommit = "old"
        state.baseText = "base"

        try folder.createIfMissing()
        try folder.writeNote("base")
        try folder.writeHistory([Version(id: "old", date: .now, text: "base")])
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
        let pull = Task { await model.pullRemoteChanges() }

        for await _ in remote.firstRequestArrived.stream {}

        model.noteChanged(to: "base\nmac")
        model.show(model.history.versions[0])
        let firstSave = model.saveNow()
        let secondSave = model.saveNow()
        remote.letFirstRequestThrough.continuation.finish()
        await pull.value
        try await secondSave.value

        let uploadedText = await remote.uploadedText

        #expect(firstSave == secondSave)
        #expect(uploadedText == "base\nmac\nphone")
        #expect(try folder.readNote() == uploadedText)
        #expect(try folder.readState()?.baseText == uploadedText)
        #expect(model.pastVersion?.id == "old")
    }

    @Test("a repository switch stops when the outgoing note can't be sent")
    func failedOutgoingSaveStopsSwitch() async throws {
        let remote = PausedRemote(noteFromOtherDevice: "base")
        remote.letFirstRequestThrough.continuation.finish()
        await remote.refuseWrites()
        let model = try await model(connectedTo: remote)
        model.noteChanged(to: "unsent")

        await #expect(throws: URLError.self) {
            try await model.switchRepository {
                Issue.record("The destination was opened after the outgoing write failed")

                throw CancellationError()
            }
        }

        #expect(model.connectedRepository == "old/notes")
        #expect(model.text == "unsent")
        #expect(try folder.readNote() == "unsent")
        #expect(!model.isChangingRepository)
    }

    @Test("signing out waits for the pull that is under way")
    func signOutWaitsForPull() async throws {
        let remote = PausedRemote()
        let model = try await model(connectedTo: remote)
        let pull = Task { await model.pullRemoteChanges() }

        for await _ in remote.firstRequestArrived.stream {}

        let logOut = Task { try await model.logOut() }
        remote.letFirstRequestThrough.continuation.finish()
        try await logOut.value
        await pull.value

        #expect(model.connectedRepository == nil)
        #expect(try folder.readState() == nil)
        #expect(model.text == "base\nphone")
    }

    @Test("a version that could not be written is saved by the next save")
    func failedHistoryWriteIsRetried() async throws {
        let model = AppModel(folder: folder)
        try await model.loadNote()
        model.noteChanged(to: "draft")
        let directoryInPlaceOfHistoryFile = folder.root.appending(path: ".rhei/history.json")
        try FileManager.default.createDirectory(at: directoryInPlaceOfHistoryFile, withIntermediateDirectories: false)

        await #expect(throws: (any Error).self) {
            try await model.saveNow().value
        }

        let versionsAfterFailedSave = model.history.versions
        let errorAfterFailedSave = model.errorMessage
        try FileManager.default.removeItem(at: directoryInPlaceOfHistoryFile)
        try await model.saveNow().value

        #expect(versionsAfterFailedSave.isEmpty)
        #expect(errorAfterFailedSave != nil)
        #expect(try folder.readHistory().map(\.text) == ["draft"])
        #expect(model.history.versions.map(\.text) == ["draft"])
        #expect(model.errorMessage == nil)
    }
}
