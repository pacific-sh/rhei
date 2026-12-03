import Foundation
import Observation
import RheiGitHub
import RheiNote
import RheiSync

@MainActor @Observable
final class GitHubAccount {
    private static let loginKey = "githubLogin"

    private(set) var login: String?
    private(set) var repositories: [GitHubAPI.Repository] = []
    private(set) var api: GitHubAPI?

    func restoreSavedLogin() {
        guard let savedToken = TokenStore.load() else { return }

        api = GitHubAPI(token: savedToken)
        login = UserDefaults.standard.string(forKey: Self.loginKey)
    }

    func signIn(with code: DeviceLogin.Code) async throws {
        let token = try await DeviceLogin.waitForToken(code)
        let api = GitHubAPI(token: token)
        let user = try await api.user()

        try TokenStore.save(token)
        UserDefaults.standard.set(user.login, forKey: Self.loginKey)

        self.api = api
        login = user.login
    }

    func signOut() {
        let isSignedIn = api != nil

        if isSignedIn {
            TokenStore.delete()
            UserDefaults.standard.removeObject(forKey: Self.loginKey)
        }

        api = nil
        login = nil
        repositories = []
    }

    func loadRepositories() async throws {
        guard let api else { return }

        let loadedRepositories = try await api.ownedRepositoriesMostRecentFirst()
        try Task.checkCancellation()

        let isStillSameAccount = self.api?.token == api.token

        guard isStillSameAccount else { return }

        repositories = loadedRepositories
    }

    func createRepository(_ name: String) async throws -> GitHubAPI.Repository {
        guard let api else { throw CancellationError() }

        let newRepository = try await api.createPrivateRepository(name)
        repositories.insert(newRepository, at: 0)

        return newRepository
    }

    /// An empty repository first receives the history kept in git, so every
    /// device shares one timeline.
    func destination(
        for repository: GitHubAPI.Repository, importingHistoryFrom gitRepository: GitRepository?
    ) async throws -> RepositoryDestination {
        guard let api else { throw CancellationError() }

        let user = try await api.user()

        let state = SyncState(
            repository: repository.fullName,
            branch: repository.defaultBranch,
            authorName: user.name ?? user.login,
            authorEmail: user.privateCommitEmail
        )

        let note = GitHubNote(api: api, state: state)
        var destination = RepositoryDestination(remote: note, state: state)

        if let gitRepository, try await note.head(ifNoneMatch: nil) == .empty {
            destination.importedCommit = try await gitRepository.pushHistory(
                toGitHub: state.repository, branch: state.branch, token: api.token
            )
        }

        return destination
    }
}
