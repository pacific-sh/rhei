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

    private var contentsPath: String { "/repos/\(repository)/contents/\(path)" }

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

    // MARK: Reading

    public func head(ifNoneMatch etag: String?) async throws -> RemoteHead {
        struct Reference: Decodable {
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
        guard let contents = try await contents(at: commit) else { return nil }

        guard let text = try await text(of: contents, at: commit) else {
            throw URLError(.cannotDecodeContentData)
        }

        return RemoteFile(text: text, blob: contents.sha)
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

    // MARK: Writing

    public func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit {
        struct NewCommit: Encodable {
            struct Person: Encodable {
                let name: String
                let email: String
                let date: String
            }

            let message: String
            let branch: String
            let content: String
            let sha: String?
            let committer: Person
            let author: Person
        }

        struct Written: Decodable {
            let content: GitObject
            let commit: GitObject
        }

        let timestamp = date.formatted(.iso8601)
        let person = NewCommit.Person(name: authorName, email: authorEmail, date: timestamp)

        let newCommit = NewCommit(
            message: "rhei: \(timestamp)",
            branch: branch,
            content: Data(text.utf8).base64EncodedString(),
            sha: blob,
            committer: person,
            author: person
        )

        do {
            let written = try await api.send(contentsPath, method: .put, body: newCommit).decoded(as: Written.self)

            return PushedCommit(commit: written.commit.sha, blob: written.content.sha, date: date)
        } catch let rejection as GitHubError where rejection.status == 409 || rejection.status == 422 {
            // GitHub answers with these codes for permanent failures too.
            if try await noteChanged(since: blob) {
                throw RemoteMoved()
            }

            throw rejection
        }
    }

    // MARK: The contents API

    private struct GitObject: Decodable {
        let sha: String
    }

    private struct Contents: Decodable {
        let sha: String
        let encoding: String
        let content: String
    }

    private func contents(at reference: String) async throws -> Contents? {
        let noteIsMissing = 404

        let response = try await api.send(
            contentsPath,
            query: ["ref": reference],
            headers: ["Accept": "application/vnd.github.object+json"],
            acceptingStatuses: [noteIsMissing]
        )

        return response.status == noteIsMissing ? nil : try response.decoded()
    }

    private func text(of contents: Contents, at commit: String) async throws -> String? {
        let bytes: Data? = switch contents.encoding {
        case "base64":
            Data(base64Encoded: contents.content.filter { !$0.isNewline })

        case "none":
            try await rawContents(at: commit)

        default:
            nil
        }

        return bytes.flatMap { String(data: $0, encoding: .utf8) }
    }

    /// A note too large to come inline has the encoding "none".
    private func rawContents(at commit: String) async throws -> Data {
        let response = try await api.send(
            contentsPath,
            query: ["ref": commit],
            headers: ["Accept": "application/vnd.github.raw+json"]
        )

        return response.data
    }

    private func noteChanged(since blob: String?) async throws -> Bool {
        do {
            let currentBlob = try await contents(at: branch)?.sha

            return currentBlob != blob
        } catch {
            try Task.checkCancellation()

            return false
        }
    }
}
