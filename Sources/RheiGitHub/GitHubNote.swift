import Foundation
import RheiSync

/// `note.txt` on one branch of one repository.
public struct GitHubNote: NoteRemote {
    public let api: GitHubAPI
    public let repository: String
    public let branch: String
    public let authorName: String
    public let authorEmail: String
    public let path: String

    public init(
        api: GitHubAPI, repository: String, branch: String,
        authorName: String, authorEmail: String, path: String = "note.txt"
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
            api: api, repository: state.repository, branch: state.branch,
            authorName: state.authorName, authorEmail: state.authorEmail
        )
    }

    // MARK: Reading

    public func head(ifNoneMatch etag: String?) async throws -> RemoteHead {
        struct Reference: Decodable { let object: GitObject }
        let response = try await api.send(
            "/repos/\(repository)/git/ref/heads/\(branch)",
            headers: etag.map { ["If-None-Match": $0] } ?? [:],
            accepting: [404, 409]
        )
        switch response.status {
        case 304: return .unchanged
        case 404, 409: return .empty // no branch yet, or no commits at all
        default: return .at(commit: try response.decoded(as: Reference.self).object.sha, etag: response.etag)
        }
    }

    public func file(at commit: String) async throws -> RemoteFile? {
        guard let file = try await contents(at: commit) else { return nil }
        guard let text = try await text(of: file, at: commit) else { throw URLError(.cannotDecodeContentData) }
        return RemoteFile(text: text, blob: file.sha)
    }

    public func commits(after commit: String?) async throws -> [RemoteCommit] {
        struct Item: Decodable {
            struct Commit: Decodable {
                struct Person: Decodable { let date: Date }
                let committer: Person
            }
            let sha: String
            let commit: Commit
        }
        // GitHub lists the newest first.
        var found: [RemoteCommit] = []
        pages: for page in 1... {
            let query = ["sha": branch, "path": path, "per_page": "100", "page": String(page)]
            let items = try await api.send("/repos/\(repository)/commits", query: query).decoded(as: [Item].self)
            for item in items {
                if item.sha == commit { break pages }
                found.append(RemoteCommit(sha: item.sha, date: item.commit.committer.date))
            }
            if items.count < 100 { break }
        }
        return found.reversed()
    }

    // MARK: Writing

    public func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit {
        struct Commit: Encodable {
            struct Person: Encodable {
                let name: String
                let email: String
                let date: String
            }
            let message: String
            let branch: String
            /// The note, in base64.
            let content: String
            /// The file this replaces; nil creates it.
            let sha: String?
            let committer: Person
            let author: Person
        }
        struct Written: Decodable {
            let content: GitObject
            let commit: GitObject
        }

        let stamp = date.formatted(.iso8601)
        let person = Commit.Person(name: authorName, email: authorEmail, date: stamp)
        let commit = Commit(
            message: "rhei: \(stamp)", branch: branch, content: Data(text.utf8).base64EncodedString(),
            sha: blob, committer: person, author: person
        )
        do {
            let written = try await api.send(contentsPath, method: .put, body: commit).decoded(as: Written.self)
            return PushedCommit(commit: written.commit.sha, blob: written.content.sha, date: date)
        } catch let rejection as GitHubError where rejection.status == 409 || rejection.status == 422 {
            // GitHub also uses these codes for permanent failures. Retry only
            // when another device really did push in between.
            if try await noteChanged(since: blob) { throw RemoteMoved() }
            throw rejection
        }
    }

    /// The note on the branch is no longer `blob`. False when that can't be told.
    private func noteChanged(since blob: String?) async throws -> Bool {
        do {
            return try await contents(at: branch)?.sha != blob
        } catch {
            try Task.checkCancellation()
            return false
        }
    }

    // MARK: The contents API

    private var contentsPath: String { "/repos/\(repository)/contents/\(path)" }

    private struct GitObject: Decodable {
        let sha: String
    }

    private struct File: Decodable {
        let sha: String
        let encoding: String
        let content: String
    }

    /// The note as GitHub describes it at a commit or branch; nil when it is not there.
    private func contents(at ref: String) async throws -> File? {
        let response = try await api.send(
            contentsPath, query: ["ref": ref],
            headers: ["Accept": "application/vnd.github.object+json"], accepting: [404]
        )
        return response.status == 404 ? nil : try response.decoded()
    }

    /// nil when the content is not UTF-8 text in an encoding GitHub documents.
    private func text(of file: File, at commit: String) async throws -> String? {
        let bytes: Data? = switch file.encoding {
        case "base64":
            Data(base64Encoded: file.content.filter { !$0.isNewline })
        case "none":
            // Too large to come inline: ask for the bytes themselves.
            try await api.send(
                contentsPath, query: ["ref": commit], headers: ["Accept": "application/vnd.github.raw+json"]
            ).data
        default:
            nil
        }
        return bytes.flatMap { String(data: $0, encoding: .utf8) }
    }
}
