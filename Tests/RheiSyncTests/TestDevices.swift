import Foundation
import RheiNote
@testable import RheiSync

/// The notes folders of the devices in a test. A class, so that the folders
/// are removed when the test ends.
final class TestDevices {
    private let scratch = FileManager.default.temporaryDirectory.appending(path: "rhei-sync-\(UUID().uuidString)")

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }

    func folder(of device: String = "mac") throws -> NoteFolder {
        let folder = NoteFolder(root: scratch.appending(path: device))
        try folder.createIfMissing()

        return folder
    }

    func syncer(_ folder: NoteFolder, _ remote: FakeRemote, repository: String = "me/notes") -> Syncer {
        Syncer(folder: folder, remote: remote, checkpoint: Checkpoint(repository: repository, branch: "main"))
    }
}
