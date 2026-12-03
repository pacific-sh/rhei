#if os(macOS)
import Foundation
import Testing
@testable import RheiCore

final class GitRepositoryTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "rhei-git-\(UUID().uuidString)")

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test("every commit of the note is a version, oldest first")
    func everyCommitIsAVersion() async throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let texts = ["", "santander", "santander\n\nwrite more! ✍️"]
        try git("init", "-q", "-b", "main")
        for text in texts {
            try Data(text.utf8).write(to: root.appending(path: "note.txt"))
            try git("add", "note.txt")
            try git("-c", "user.name=Rhei", "-c", "user.email=rhei@localhost", "commit", "-q", "-m", "version")
        }
        #expect(try await GitRepository(root: root).versions().map(\.text) == texts)
    }

    private func git(_ arguments: String...) throws {
        _ = try Git.run(["-C", root.path] + arguments)
    }
}
#endif
