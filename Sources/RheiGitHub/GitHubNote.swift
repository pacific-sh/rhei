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
    private static let commitsPerQuery = 25
    private static let maximumConcurrentQueries = 8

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

    public init(api: GitHubAPI, checkpoint: Checkpoint) {
        self.init(
            api: api,
            repository: checkpoint.repository,
            branch: checkpoint.branch,
            authorName: checkpoint.authorName,
            authorEmail: checkpoint.authorEmail
        )
    }

    /// Nothing is agreed with the repository yet.
    public var checkpointBeforeFirstSync: Checkpoint {
        Checkpoint(repository: repository, branch: branch, authorName: authorName, authorEmail: authorEmail)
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
        try await noteFile.read(at: commit)
    }

    public func texts(at commits: [String]) async throws -> [String: String] {
        let batches = stride(from: 0, to: commits.count, by: Self.commitsPerQuery).map { start in
            Array(commits[start..<min(start + Self.commitsPerQuery, commits.count)])
        }

        var texts: [String: String] = [:]

        try await withThrowingTaskGroup(of: [String: String].self) { queries in
            var remainingBatches = batches.makeIterator()

            for _ in 0..<Self.maximumConcurrentQueries {
                guard let batch = remainingBatches.next() else { break }

                queries.addTask { try await noteFile.texts(at: batch) }
            }

            while let batchTexts = try await queries.next() {
                texts.merge(batchTexts) { _, new in new }

                if let batch = remainingBatches.next() {
                    queries.addTask { try await noteFile.texts(at: batch) }
                }
            }
        }

        return texts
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
            return try await noteFile.write(text, replacing: blob, on: branch, by: author, at: date)
        } catch RemoteError.other(let status, let message) where status == 409 || status == 422 {
            // GitHub answers with these codes for permanent failures too.
            if try await noteChanged(since: blob) {
                throw RemoteMoved()
            }

            throw RemoteError.other(status: status, message: message)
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
