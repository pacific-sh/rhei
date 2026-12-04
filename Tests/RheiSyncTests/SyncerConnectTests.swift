import Foundation
import RheiNote
import Testing
@testable import RheiSync

struct SyncerConnectTests {
    private let devices = TestDevices()

    @Test("an empty repository gets this device's note")
    func emptyRepositoryGetsNote() async throws {
        let remote = FakeRemote()
        let folder = try devices.folder()

        let outcome = try await devices.syncer(folder, remote).connect(localText: "santander")

        #expect(outcome.text == "santander")
        #expect(await remote.text == "santander")
        #expect(try folder.readHistory().map(\.text) == ["santander"])
    }

    @Test("a repository with a note replaces this device's note and history")
    func existingRepositoryWins() async throws {
        let remote = FakeRemote(text: "from the mac")
        await remote.pushFromElsewhere("from the mac\nsecond")
        let folder = try devices.folder(of: "phone")

        let outcome = try await devices.syncer(folder, remote).connect(localText: "scribbles on the phone")

        #expect(outcome.text == "from the mac\nsecond")
        #expect(outcome.history?.versions.map(\.text) == ["from the mac", "from the mac\nsecond"])
        #expect(try folder.readHistory().count == 2)
        #expect(await remote.successfulPuts == 0)
    }

    @Test("an empty note in the repository is a note, and replaces this device's")
    func emptyRemoteNoteWins() async throws {
        let remote = FakeRemote(text: "")

        let outcome = try await devices.syncer(try devices.folder(), remote).connect(localText: "local")

        #expect(outcome.text.isEmpty)
        #expect(await remote.successfulPuts == 0)
    }

    @Test("a repository with only a README keeps this device's draft")
    func repositoryWithoutNoteKeepsDraft() async throws {
        let repositoryWithoutNote = FakeRemote(text: nil)
        let device = devices.syncer(try devices.folder(), repositoryWithoutNote)

        let outcome = try await device.connect(localText: "unsaved draft")
        _ = try await device.push(localText: outcome.text)

        #expect(outcome.text == "unsaved draft")
        #expect(await repositoryWithoutNote.text == "unsaved draft")
    }

    @Test("connecting again to the repository last synced with keeps what was typed since")
    func reconnectingKeepsTyping() async throws {
        let remote = FakeRemote()
        let folder = try devices.folder()
        _ = try await devices.syncer(folder, remote).connect(localText: "list")

        let outcome = try await devices.syncer(folder, remote).connect(localText: "list\n\ntyped while logged out")

        #expect(outcome.text == "list\n\ntyped while logged out")
        #expect(await remote.text == outcome.text)
    }

    @Test("connecting again to the repository last synced with merges both sides' edits")
    func reconnectingMerges() async throws {
        let remote = FakeRemote()
        let folder = try devices.folder()
        _ = try await devices.syncer(folder, remote).connect(localText: "list")
        await remote.pushFromElsewhere("list\n\nfrom phone")

        let outcome = try await devices.syncer(folder, remote).connect(localText: "list\n\ntyped while logged out")

        #expect(outcome.text.contains("from phone") && outcome.text.contains("typed while logged out"))
        #expect(await remote.text == outcome.text)
    }

    @Test("coming back to a repository restores its note")
    func reconnectingRestoresNote() async throws {
        let folder = try devices.folder()
        let personal = FakeRemote(text: "personal")
        let work = FakeRemote(text: "work")

        let personalFirst = devices.syncer(folder, personal, repository: "me/personal")
        let thenWork = devices.syncer(folder, work, repository: "me/work")
        let backAtPersonal = devices.syncer(folder, personal, repository: "me/personal")

        let atPersonal = try await personalFirst.connect(localText: "welcome")
        let atWork = try await thenWork.connect(localText: atPersonal.text)
        let reconnected = try await backAtPersonal.connect(localText: atWork.text)
        _ = try await backAtPersonal.push(localText: reconnected.text)

        #expect(await personal.text == "personal")
    }
}
