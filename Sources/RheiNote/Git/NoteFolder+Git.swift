#if os(macOS)
import Foundation

extension NoteFolder {
    public var gitRepository: GitRepository? {
        let isGitRepository = FileManager.default.fileExists(atPath: root.appending(path: ".git").path)

        return isGitRepository ? GitRepository(root: root) : nil
    }

    func importGitHistoryIfNeverImported() async throws {
        guard !hasHistory, let gitRepository else { return }

        try writeHistory(await gitRepository.versions())
    }
}
#endif
