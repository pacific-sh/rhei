import Foundation
import RheiSync
import Testing
@testable import RheiGitHub

/// Reads a real repository. Runs only with RHEI_GITHUB_TOKEN and
/// RHEI_GITHUB_REPO set, and never writes.
struct GitHubReadTests {
    private static let environment = ProcessInfo.processInfo.environment
    private static let token = environment["RHEI_GITHUB_TOKEN"]
    private static let repositoryName = environment["RHEI_GITHUB_REPO"]
    private static let notePath = environment["RHEI_GITHUB_PATH"] ?? "note.txt"

    @Test("reads the head, the note and its commits", .enabled(if: token != nil && repositoryName != nil))
    func readsRepository() async throws {
        let credentials = Credentials(accessToken: try #require(Self.token), refreshToken: nil)
        let api = GitHubAPI(credentials: credentials, saveRenewed: { _ in })
        let user = try await api.user()
        let ownedRepositories = try await api.ownedRepositoriesMostRecentFirst()
        let repository = try #require(ownedRepositories.first { $0.fullName == Self.repositoryName })

        let note = GitHubNote(
            api: api,
            repository: repository.fullName,
            branch: repository.defaultBranch,
            authorName: user.name ?? user.login,
            authorEmail: user.privateCommitEmail,
            path: Self.notePath
        )

        guard case .at(let headCommit, let etag) = try await note.head(ifNoneMatch: nil) else {
            Issue.record("expected a branch head")

            return
        }

        let noteAtHead = try #require(try await note.file(at: headCommit))
        let commits = try await note.commits(after: nil)
        let newestCommit = try #require(commits.last)
        let texts = try await note.texts(at: commits.map(\.sha))

        #expect(try await note.head(ifNoneMatch: etag) == .unchanged)
        #expect(texts[newestCommit.sha] == noteAtHead.text)
        #expect(!noteAtHead.blob.isEmpty)
        #expect(commits == commits.sorted { $0.date <= $1.date })
        #expect(try await note.commits(after: newestCommit.sha).isEmpty)
    }
}
