import Foundation
import RheiNote
import Testing
@testable import RheiSync

struct SyncerRaceTests {
    private let devices = TestDevices()

    @Test("a push racing another device's push retries after merging")
    func pushRace() async throws {
        let remote = FakeRemote()
        let mac = devices.syncer(try devices.folder(), remote)
        _ = try await mac.connect(localText: "a")
        await remote.pushFromElsewhereBeforeNextPut("a\nphone")

        let outcome = try await mac.push(localText: "a\nmac")

        #expect(outcome.text.contains("phone") && outcome.text.contains("mac"))
        #expect(await remote.text == outcome.text)
    }

    @Test("a push gives up after losing the race twice, and keeps its base")
    func pushStopsAfterSecondConflict() async throws {
        let remote = FakeRemote(text: "base")
        let folder = try devices.folder()
        let device = devices.syncer(folder, remote)
        _ = try await device.connect(localText: "")
        await remote.failNextPuts(with: [RemoteMoved(), RemoteMoved()])

        await #expect(throws: RemoteMoved.self) {
            try await device.push(localText: "new")
        }

        #expect(await remote.putAttempts == 2)
        #expect(try folder.readCheckpoint()?.baseText == "base")
    }

    @Test("retrying after a failed upload still takes in the other device's edit")
    func retryAfterFailedUpload() async throws {
        let remote = FakeRemote(text: "base")
        let folder = try devices.folder()
        let device = devices.syncer(folder, remote)
        _ = try await device.connect(localText: "base")
        await remote.pushFromElsewhere("base\nphone")
        await remote.failNextPuts(with: [URLError(.networkConnectionLost)])

        await #expect(throws: URLError.self) {
            try await device.push(localText: "base\nmac")
        }

        let checkpointAfterFailure = try #require(try folder.readCheckpoint())
        let relaunchedDevice = Syncer(folder: folder, remote: remote, checkpoint: checkpointAfterFailure)
        _ = try await relaunchedDevice.push(localText: "base\nmac")

        #expect(checkpointAfterFailure.baseText == "base")
        #expect(await remote.text == "base\nmac\nphone")
    }
}
