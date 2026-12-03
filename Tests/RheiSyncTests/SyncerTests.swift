import Foundation
import Testing
import RheiNote
@testable import RheiSync

/// A suite is a class so that its folders are removed when a test ends.
final class SyncerTests {
    private let scratch = FileManager.default.temporaryDirectory.appending(path: "rhei-sync-\(UUID().uuidString)")

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }

    /// One device's notes folder.
    private func folder(_ name: String = "mac") throws -> NoteFolder {
        let folder = NoteFolder(root: scratch.appending(path: name))
        try folder.prepare()
        return folder
    }

    private func syncer(_ folder: NoteFolder, _ remote: FakeRemote, repository: String = "me/notes") -> Syncer {
        Syncer(folder: folder, remote: remote, state: SyncState(repository: repository, branch: "main"))
    }

    // MARK: Connecting

    @Test("an empty repository gets this device's note")
    func emptyRepositoryGetsNote() async throws {
        let remote = FakeRemote()
        let folder = try folder()
        let outcome = try await syncer(folder, remote).connect(localText: "santander")
        #expect(outcome.text == "santander")
        #expect(await remote.text == "santander")
        #expect(try folder.readHistory().map(\.text) == ["santander"])
    }

    @Test("a repository with a note replaces this device's note and history")
    func existingRepositoryWins() async throws {
        let remote = FakeRemote(text: "from the mac")
        await remote.pushFromElsewhere("from the mac\nsecond")
        let folder = try folder("phone")
        let outcome = try await syncer(folder, remote).connect(localText: "scribbles on the phone")
        #expect(outcome.text == "from the mac\nsecond")
        #expect(outcome.history?.versions.map(\.text) == ["from the mac", "from the mac\nsecond"])
        #expect(try folder.readHistory().count == 2)
        #expect(await remote.puts == 0)
    }

    @Test("an empty note in the repository is a note, and replaces this device's")
    func emptyRemoteNoteWins() async throws {
        let remote = FakeRemote(text: "")
        let outcome = try await syncer(try folder(), remote).connect(localText: "local")
        #expect(outcome.text.isEmpty)
        #expect(await remote.puts == 0)
    }

    @Test("a repository with only a README keeps this device's draft")
    func repositoryWithoutNoteKeepsDraft() async throws {
        let remote = FakeRemote(text: nil)
        let device = syncer(try folder(), remote)
        let outcome = try await device.connect(localText: "unsaved draft")
        _ = try await device.push(localText: outcome.text)
        #expect(outcome.text == "unsaved draft")
        #expect(await remote.text == "unsaved draft")
    }

    @Test("a draft survives sending this device's git history to the repository")
    func draftSurvivesGitImport() async throws {
        let remote = FakeRemote(text: "imported")
        let imported = try #require(await remote.commits.last?.sha)
        await remote.pushFromElsewhere("imported\nphone")
        let device = syncer(try folder(), remote)
        let outcome = try await device.connect(localText: "imported\nmac", importedCommit: imported)
        #expect(outcome.text == "imported\nmac\nphone")
    }

    @Test("coming back to a repository restores its note")
    func reconnectingRestoresNote() async throws {
        let folder = try folder()
        let personal = FakeRemote(text: "personal")
        let work = FakeRemote(text: "work")
        let first = try await syncer(folder, personal, repository: "me/personal").connect(localText: "welcome")
        let second = try await syncer(folder, work, repository: "me/work").connect(localText: first.text)
        let back = syncer(folder, personal, repository: "me/personal")
        let third = try await back.connect(localText: second.text)
        _ = try await back.push(localText: third.text)
        #expect(await personal.text == "personal")
    }

    // MARK: Pulling and pushing

    @Test("pulling merges what another device pushed, without committing")
    func pullMerges() async throws {
        let remote = FakeRemote()
        let mac = syncer(try folder(), remote)
        _ = try await mac.connect(localText: "a\n\nb")
        await remote.pushFromElsewhere("a\n\nb\n\nfrom phone")

        let outcome = try await mac.pull(localText: "a\n\nb\n\ntyped on mac")
        #expect(outcome.text.contains("from phone") && outcome.text.contains("typed on mac"))
        #expect(outcome.history?.versions.count == 2)
        #expect(await remote.puts == 1) // only the first connect

        let synced = await mac.state.lastSynced
        #expect(try await mac.pull(localText: outcome.text).history == nil) // nothing new now
        #expect(await mac.state.lastSynced == synced) // and a check alone is not a sync
    }

    @Test("pushing sends the note once, and only when it changed")
    func pushOnlyChanges() async throws {
        let remote = FakeRemote()
        let folder = try folder()
        let mac = syncer(folder, remote)
        _ = try await mac.connect(localText: "a")
        _ = try await mac.push(localText: "a")
        #expect(await remote.puts == 1)
        _ = try await mac.push(localText: "a\nb")
        #expect(await remote.puts == 2)
        #expect(try folder.readHistory().map(\.text) == ["a", "a\nb"])
    }

    @Test("two devices end up with the same note")
    func devicesConverge() async throws {
        let remote = FakeRemote()
        let mac = syncer(try folder("mac"), remote)
        let phone = syncer(try folder("phone"), remote)
        _ = try await mac.connect(localText: "list\n\nmilk")
        let onPhone = try await phone.connect(localText: "").text

        // Both edit offline, then each pushes.
        let fromMac = try await mac.push(localText: "list\n\nmilk\n\nbread")
        let fromPhone = try await phone.push(localText: onPhone + "\n\nbattery")
        let macAgain = try await mac.pull(localText: fromMac.text)

        #expect(fromPhone.text.contains("bread") && fromPhone.text.contains("battery"))
        #expect(macAgain.history != nil)
        #expect(macAgain.text == fromPhone.text)
        #expect(await remote.text == fromPhone.text)
    }

    // MARK: Races and failures

    @Test("a push racing another device's push retries after merging")
    func pushRace() async throws {
        let remote = FakeRemote()
        let mac = syncer(try folder(), remote)
        _ = try await mac.connect(localText: "a")
        // The phone pushes after the mac pulled but before the mac's push lands.
        await remote.setSneakIn("a\nphone")
        let outcome = try await mac.push(localText: "a\nmac")
        #expect(outcome.text.contains("phone") && outcome.text.contains("mac"))
        #expect(await remote.text == outcome.text)
    }

    @Test("a push gives up after losing the race twice, and keeps its base")
    func pushStopsAfterSecondConflict() async throws {
        let remote = FakeRemote(text: "base")
        let folder = try folder()
        let device = syncer(folder, remote)
        _ = try await device.connect(localText: "")
        await remote.rejectNextWrites([RemoteMoved(), RemoteMoved()])
        await #expect(throws: RemoteMoved.self) { try await device.push(localText: "new") }
        #expect(await remote.putAttempts == 2)
        #expect(try folder.readState()?.baseText == "base")
    }

    @Test("retrying after a failed upload still takes in the other device's edit")
    func retryAfterFailedUpload() async throws {
        let remote = FakeRemote(text: "base")
        let folder = try folder()
        let device = syncer(folder, remote)
        _ = try await device.connect(localText: "base")
        await remote.pushFromElsewhere("base\nphone")
        await remote.rejectNextWrites([URLError(.networkConnectionLost)])
        await #expect(throws: URLError.self) { try await device.push(localText: "base\nmac") }

        let checkpoint = try #require(try folder.readState())
        #expect(checkpoint.baseText == "base")
        let relaunched = Syncer(folder: folder, remote: remote, state: checkpoint)
        _ = try await relaunched.push(localText: "base\nmac")
        #expect(await remote.text == "base\nmac\nphone")
    }
}
