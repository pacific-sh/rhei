import Foundation
import Observation
import RheiGitHub

@MainActor @Observable
final class GitHubAccount {
    private(set) var login: String?
    private(set) var repositories: [GitHubAPI.Repository] = []
    private(set) var api: GitHubAPI?

    func restoreSavedLogin() {
        guard let savedCredentials = TokenStore.load() else { return }

        api = GitHubAPI(credentials: savedCredentials, saveRenewed: TokenStore.save)
        login = UserDefaults.standard.string(forKey: Preferences.githubLogin)
    }

    func signIn(with code: DeviceLogin.Code) async throws {
        let credentials = try await DeviceLogin.waitForCredentials(code)
        let api = GitHubAPI(credentials: credentials, saveRenewed: TokenStore.save)
        let user = try await api.user()

        try TokenStore.save(credentials)
        UserDefaults.standard.set(user.login, forKey: Preferences.githubLogin)

        self.api = api
        login = user.login
    }

    func signOut() {
        let isSignedIn = api != nil

        if isSignedIn {
            TokenStore.delete()
            UserDefaults.standard.removeObject(forKey: Preferences.githubLogin)
        }

        api = nil
        login = nil
        repositories = []
    }

    func loadRepositories() async throws {
        guard let api else { return }

        let loadedRepositories = try await api.ownedRepositoriesMostRecentFirst()
        try Task.checkCancellation()

        let isStillSameAccount = self.api === api

        guard isStillSameAccount else { return }

        repositories = loadedRepositories
    }

    func createRepository(_ name: String) async throws -> GitHubAPI.Repository {
        guard let api else { throw CancellationError() }

        let newRepository = try await api.createPrivateRepository(name)
        repositories.insert(newRepository, at: 0)

        return newRepository
    }

    /// The account signs every commit to the note.
    func note(in repository: GitHubAPI.Repository) async throws -> GitHubNote {
        guard let api else { throw CancellationError() }

        let user = try await api.user()

        return GitHubNote(
            api: api,
            repository: repository.fullName,
            branch: repository.defaultBranch,
            authorName: user.name ?? user.login,
            authorEmail: user.privateCommitEmail
        )
    }
}
