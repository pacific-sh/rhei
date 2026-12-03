#if os(macOS)
import Foundation

extension NoteFolder {
    public var gitHistory: GitHistory? {
        let isGitRepository = FileManager.default.fileExists(atPath: root.appending(path: ".git").path)

        return isGitRepository ? GitHistory(root: root) : nil
    }

    func importGitHistoryIfNeverImported() async throws {
        guard !hasHistory, let gitHistory else { return }

        try writeHistory(await gitHistory.versions())
    }
}
#endif
