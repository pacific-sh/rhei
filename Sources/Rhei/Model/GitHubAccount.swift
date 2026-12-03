import Foundation
import Observation
import RheiCore

struct RepositoryDestination {
    let remote: any NoteRemote
    let state: SyncState
    var importedCommit: String?
}

@MainActor @Observable
final class GitHubAccount {
    private static let loginKey = "githubLogin"
    private(set) var login: String?
    private(set) var repositories: [GitHubAPI.Repository] = []
    private(set) var api: GitHubAPI?

    func restore() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["RHEI_DIR"] != nil { return }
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

    func loadRepositories() async throws {
        guard let api else { return }
        let result = try await api.repositories()
        try Task.checkCancellation()
        guard self.api?.token == api.token else { return }
        repositories = result
    }

    func createRepository(_ name: String) async throws -> GitHubAPI.Repository {
        guard let api else { throw CancellationError() }
        let repository = try await api.createPrivateRepository(name)
        repositories.insert(repository, at: 0)
        return repository
    }

    func destination(for repository: GitHubAPI.Repository, importing git: GitRepository?) async throws -> RepositoryDestination {
        guard let api else { throw CancellationError() }
        let user = try await api.user()
        let state = SyncState(repository: repository.fullName, branch: repository.defaultBranch,
                              authorName: user.name ?? user.login, authorEmail: user.email)
        let note = GitHubNote(api: api, state: state)
        var destination = RepositoryDestination(remote: note, state: state)
        if let git, try await note.head(ifNoneMatch: nil) == .empty {
            destination.importedCommit = try await Task.detached {
                try git.pushHistory(toGitHub: state.repository, branch: state.branch, token: api.token)
            }.value
        }
        return destination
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

    #if DEBUG
    func preview() {
        login = "esafev"
        repositories = ["esafev/notes", "esafev/obsidian-vault", "esafev/dotfiles"].map {
            GitHubAPI.Repository(fullName: $0, defaultBranch: "main")
        }
    }
    #endif
}
