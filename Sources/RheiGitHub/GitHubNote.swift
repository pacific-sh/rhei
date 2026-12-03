import Foundation
import RheiSync

public struct GitHubNote: NoteRemote {
    public let api: GitHubAPI
    public let repository: String
    public let branch: String
    public let authorName: String
    public let authorEmail: String
    public let path: String

    private static let commitsPerPage = 100

    private var noteFile: RepositoryFile {
        RepositoryFile(api: api, repository: repository, path: path)
    }

    public init(
        api: GitHubAPI,
        repository: String,
        branch: String,
        authorName: String,
        authorEmail: String,
        path: String = "note.txt"
    ) {
        self.api = api
        self.repository = repository
        self.branch = branch
        self.authorName = authorName
        self.authorEmail = authorEmail
        self.path = path
    }

    public init(api: GitHubAPI, state: SyncState) {
        self.init(
            api: api,
            repository: state.repository,
            branch: state.branch,
            authorName: state.authorName,
            authorEmail: state.authorEmail
        )
    }

    public func head(ifNoneMatch etag: String?) async throws -> RemoteHead {
        struct Reference: Decodable {
            struct GitObject: Decodable {
                let sha: String
            }

            let object: GitObject
        }

        let branchIsMissing = 404
        let repositoryHasNoCommits = 409

        let response = try await api.send(
            "/repos/\(repository)/git/ref/heads/\(branch)",
            headers: etag.map { ["If-None-Match": $0] } ?? [:],
            acceptingStatuses: [branchIsMissing, repositoryHasNoCommits]
        )

        switch response.status {
        case 304:
            return .unchanged

        case branchIsMissing, repositoryHasNoCommits:
            return .empty

        default:
            let reference = try response.decoded(as: Reference.self)

            return .at(commit: reference.object.sha, etag: response.etag)
        }
    }

    public func file(at commit: String) async throws -> RemoteFile? {
        guard let revision = try await noteFile.read(at: commit) else { return nil }

        return RemoteFile(text: revision.text, blob: revision.blob)
    }

    public func commits(after knownCommit: String?) async throws -> [RemoteCommit] {
        struct ListedCommit: Decodable {
            struct Details: Decodable {
                struct Committer: Decodable {
                    let date: Date
                }

                let committer: Committer
            }

            let sha: String
            let commit: Details
        }

        var newestFirst: [RemoteCommit] = []

        pages: for page in 1... {
            let query = [
                "sha": branch,
                "path": path,
                "per_page": String(Self.commitsPerPage),
                "page": String(page),
            ]

            let listedCommits = try await api.send("/repos/\(repository)/commits", query: query)
                .decoded(as: [ListedCommit].self)

            for listed in listedCommits {
                if listed.sha == knownCommit { break pages }

                newestFirst.append(RemoteCommit(sha: listed.sha, date: listed.commit.committer.date))
            }

            let isLastPage = listedCommits.count < Self.commitsPerPage

            if isLastPage { break }
        }

        return newestFirst.reversed()
    }

    public func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit {
        let author = RepositoryFile.Author(name: authorName, email: authorEmail)

        do {
            let written = try await noteFile.write(text, replacing: blob, on: branch, by: author, at: date)

            return PushedCommit(commit: written.commit, blob: written.blob, date: date)
        } catch let rejection as GitHubError where rejection.status == 409 || rejection.status == 422 {
            // GitHub answers with these codes for permanent failures too.
            if try await noteChanged(since: blob) {
                throw RemoteMoved()
            }

            throw rejection
        }
    }

    private func noteChanged(since blob: String?) async throws -> Bool {
        do {
            return try await noteFile.blob(at: branch) != blob
        } catch {
            try Task.checkCancellation()

            return false
        }
    }
}
