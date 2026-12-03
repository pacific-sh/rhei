#if os(macOS)
import Foundation

extension NoteFolder {
    /// The folder as a git repository, when an earlier Rhei kept it as one.
    public var gitRepository: GitRepository? {
        let isRepository = FileManager.default.fileExists(atPath: root.appending(path: ".git").path)
        return isRepository ? GitRepository(root: root) : nil
    }

    /// Once, for a folder an earlier Rhei kept in git: its commits become the history.
    func importGitHistory() async throws {
        guard !hasHistory, let git = gitRepository else { return }
        try writeHistory(await git.versions())
    }
}
#endif
