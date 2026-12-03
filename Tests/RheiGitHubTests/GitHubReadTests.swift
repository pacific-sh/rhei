import Foundation
import Testing
@testable import RheiGitHub
import RheiSync

/// Reads a real repository through the GitHub API. Runs only with
/// RHEI_GITHUB_TOKEN and RHEI_GITHUB_REPO set; never writes.
struct GitHubReadTests {
    private static let environment = ProcessInfo.processInfo.environment
    private static let token = environment["RHEI_GITHUB_TOKEN"]
    private static let repository = environment["RHEI_GITHUB_REPO"]
    private static let path = environment["RHEI_GITHUB_PATH"] ?? "note.txt"

    @Test("reads the head, the note and its commits", .enabled(if: token != nil && repository != nil))
    func readsRepository() async throws {
        let api = GitHubAPI(token: try #require(Self.token))
        let user = try await api.user()
        let repository = try #require(try await api.repositories().first { $0.fullName == Self.repository })
        let note = GitHubNote(
            api: api, repository: repository.fullName, branch: repository.defaultBranch,
            authorName: user.name ?? user.login, authorEmail: user.email, path: Self.path
        )

        guard case .at(let commit, let etag) = try await note.head(ifNoneMatch: nil) else {
            Issue.record("expected a branch head")
            return
        }
        #expect(try await note.head(ifNoneMatch: etag) == .unchanged)
        let file = try #require(try await note.file(at: commit))
        #expect(!file.blob.isEmpty)

        let commits = try await note.commits(after: nil)
        let last = try #require(commits.last)
        #expect(commits == commits.sorted { $0.date <= $1.date })
        #expect(try await note.commits(after: last.sha).isEmpty)
    }
}
