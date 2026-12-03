import Foundation
import RheiNote
import Testing
@testable import RheiSync

struct SyncerPushPullTests {
    private let devices = TestDevices()

    @Test("pulling merges what another device pushed, without committing")
    func pullMerges() async throws {
        let remote = FakeRemote()
        let mac = devices.syncer(try devices.folder(), remote)
        _ = try await mac.connect(localText: "a\n\nb")
        await remote.pushFromElsewhere("a\n\nb\n\nfrom phone")

        let pulled = try await mac.pull(localText: "a\n\nb\n\ntyped on mac")
        let lastSyncedAfterPull = await mac.checkpoint.lastSynced
        let pulledAgain = try await mac.pull(localText: pulled.text)

        #expect(pulled.text.contains("from phone") && pulled.text.contains("typed on mac"))
        #expect(pulled.history?.versions.count == 2)
        #expect(await remote.successfulPuts == 1)
        #expect(pulledAgain.history == nil)
        #expect(await mac.checkpoint.lastSynced == lastSyncedAfterPull)
    }

    @Test("pushing sends the note once, and only when it changed")
    func pushOnlyChanges() async throws {
        let remote = FakeRemote()
        let folder = try devices.folder()
        let mac = devices.syncer(folder, remote)
        _ = try await mac.connect(localText: "a")

        _ = try await mac.push(localText: "a")
        let putsAfterUnchangedPush = await remote.successfulPuts
        _ = try await mac.push(localText: "a\nb")

        #expect(putsAfterUnchangedPush == 1)
        #expect(await remote.successfulPuts == 2)
        #expect(try folder.readHistory().map(\.text) == ["a", "a\nb"])
    }

    @Test("two devices end up with the same note")
    func devicesConverge() async throws {
        let remote = FakeRemote()
        let mac = devices.syncer(try devices.folder(of: "mac"), remote)
        let phone = devices.syncer(try devices.folder(of: "phone"), remote)
        _ = try await mac.connect(localText: "list\n\nmilk")
        let noteOnPhone = try await phone.connect(localText: "").text

        let pushedFromMac = try await mac.push(localText: "list\n\nmilk\n\nbread")
        let pushedFromPhone = try await phone.push(localText: noteOnPhone + "\n\nbattery")
        let pulledOnMac = try await mac.pull(localText: pushedFromMac.text)

        #expect(pushedFromPhone.text.contains("bread") && pushedFromPhone.text.contains("battery"))
        #expect(pulledOnMac.history != nil)
        #expect(pulledOnMac.text == pushedFromPhone.text)
        #expect(await remote.text == pushedFromPhone.text)
    }
}
