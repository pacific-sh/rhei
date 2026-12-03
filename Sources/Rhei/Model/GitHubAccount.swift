import Foundation
import Observation
import RheiCore

/// A repository to sync with, ready to connect to.
struct RepositoryDestination {
    let remote: any NoteRemote
    let state: SyncState
    /// The commit this device's git history was sent as, when it was.
    var importedCommit: String?
}

/// Who is signed in to GitHub, and their repositories.
@MainActor @Observable
final class GitHubAccount {
    private static let loginKey = "githubLogin"

    private(set) var login: String?
    private(set) var repositories: [GitHubAPI.Repository] = []
    private(set) var api: GitHubAPI?

    /// Signs in again with the token kept from last time.
    func restore() {
        #if DEBUG
        // A run on a throwaway folder never touches the keychain.
        if Debug.folder != nil { return }
        #endif
        guard let token = TokenStore.load() else { return }
        api = GitHubAPI(token: token)
        login = UserDefaults.standard.string(forKey: Self.loginKey)
    }

    func signIn(with code: DeviceLogin.Code) async throws {
        let token = try await DeviceLogin.token(for: code)
        let api = GitHubAPI(token: token)
        let user = try await api.user()
        try TokenStore.save(token)
        self.api = api
        login = user.login
        UserDefaults.standard.set(user.login, forKey: Self.loginKey)
    }

    func signOut() {
        if api != nil {
            TokenStore.delete()
            UserDefaults.standard.removeObject(forKey: Self.loginKey)
        }
        api = nil
        login = nil
        repositories = []
    }

    func loadRepositories() async throws {
        guard let api else { return }
        let loaded = try await api.repositories()
        try Task.checkCancellation()
        // Signed out, or in as someone else, while the list was on its way.
        guard self.api?.token == api.token else { return }
        repositories = loaded
    }

    func createRepository(_ name: String) async throws -> GitHubAPI.Repository {
        guard let api else { throw CancellationError() }
        let repository = try await api.createPrivateRepository(name)
        repositories.insert(repository, at: 0)
        return repository
    }

    /// An empty repository first receives the history `git` holds, so every
    /// device shares the same timeline.
    func destination(
        for repository: GitHubAPI.Repository, importing git: GitRepository?
    ) async throws -> RepositoryDestination {
        guard let api else { throw CancellationError() }
        let user = try await api.user()
        let state = SyncState(
            repository: repository.fullName, branch: repository.defaultBranch,
            authorName: user.name ?? user.login, authorEmail: user.email
        )
        let note = GitHubNote(api: api, state: state)
        var destination = RepositoryDestination(remote: note, state: state)
        if let git, try await note.head(ifNoneMatch: nil) == .empty {
            destination.importedCommit = try await git.pushHistory(
                toGitHub: state.repository, branch: state.branch, token: api.token
            )
        }
        return destination
    }

    #if DEBUG
    func preview() {
        login = "esafev"
        repositories = ["esafev/notes", "esafev/obsidian-vault", "esafev/dotfiles"].map {
            GitHubAPI.Repository(fullName: $0, defaultBranch: "main")
        }
    }
    #endif
}
