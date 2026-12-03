import Foundation

/// `note.txt` on one branch of one repository.
public struct GitHubNote: NoteRemote {
    public let api: GitHubAPI
    public let repository: String
    public let branch: String
    public let authorName: String
    public let authorEmail: String
    public let path: String

    public init(api: GitHubAPI, repository: String, branch: String, authorName: String, authorEmail: String, path: String = "note.txt") {
        self.api = api
        self.repository = repository
        self.branch = branch
        self.authorName = authorName
        self.authorEmail = authorEmail
        self.path = path
    }

    public init(api: GitHubAPI, state: SyncState) {
        self.init(api: api, repository: state.repository, branch: state.branch, authorName: state.authorName, authorEmail: state.authorEmail)
    }

    private var contentsPath: String { "/repos/\(repository)/contents/\(path)" }

    private struct Content: Decodable {
        let sha: String
        let encoding: String
        let content: String
    }

    private func content(at ref: String) async throws -> Content? {
        let (data, response) = try await api.send(
            "GET", contentsPath, query: ["ref": ref], headers: ["Accept": "application/vnd.github.object+json"], allow: [404]
        )
        guard response.statusCode != 404 else { return nil }
        return try api.decode(Content.self, from: data)
    }

    public func head(ifNoneMatch etag: String?) async throws -> RemoteHead {
        let (data, response) = try await api.send(
            "GET", "/repos/\(repository)/git/ref/heads/\(branch)",
            headers: etag.map { ["If-None-Match": $0] } ?? [:],
            allow: [404, 409]
        )
        switch response.statusCode {
        case 304: return .unchanged
        case 404, 409: return .empty // no branch yet, or no commits at all
        default:
            let ref = try api.decode(BranchReference.self, from: data)
            return .at(commit: ref.object.sha, etag: response.value(forHTTPHeaderField: "ETag"))
        }
    }

    public func file(at commit: String) async throws -> RemoteFile? {
        guard let file = try await content(at: commit) else { return nil }
        let bytes: Data
        switch file.encoding {
        case "base64":
            let encoded = file.content.filter { !$0.isNewline }
            guard let decoded = Data(base64Encoded: encoded) else { throw URLError(.cannotDecodeContentData) }
            bytes = decoded
        case "none":
            bytes = try await api.send("GET", contentsPath, query: ["ref": commit], headers: ["Accept": "application/vnd.github.raw+json"]).data
        default:
            throw URLError(.cannotDecodeContentData)
        }
        guard let text = String(data: bytes, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
        return RemoteFile(text: text, blob: file.sha)
    }

    public func commits(after commit: String?) async throws -> [RemoteCommit] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var found: [RemoteCommit] = []
        for page in 1... {
            let query = ["sha": branch, "path": path, "per_page": "100", "page": String(page)]
            let (data, _) = try await api.send("GET", "/repos/\(repository)/commits", query: query)
            let items = try decoder.decode([CommitEntry].self, from: data)
            for item in items {
                if item.sha == commit { return found.reversed() }
                found.append(RemoteCommit(sha: item.sha, date: item.commit.committer.date))
            }
            if items.count < 100 { break }
        }
        return found.reversed()
    }

    public func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit {
        let stamp = date.formatted(.iso8601)
        let person: [String: Any] = ["name": authorName, "email": authorEmail, "date": stamp]
        var body: [String: Any] = [
            "message": "rhei: \(stamp)",
            "branch": branch,
            "content": Data(text.utf8).base64EncodedString(),
            "committer": person,
            "author": person,
        ]
        if let blob { body["sha"] = blob }
        let data: Data
        do {
            data = try await api.send("PUT", contentsPath, json: body).data
        } catch let rejection as GitHubError where rejection.status == 409 || rejection.status == 422 {
            // GitHub also uses these codes for permanent failures. Retry only
            // when the file on this branch actually differs from the one read.
            if try await fileChanged(since: blob) { throw RemoteMoved() }
            throw rejection
        }

        let result = try api.decode(FileUpdate.self, from: data)
        return PushedCommit(commit: result.commit.sha, blob: result.content.sha, date: date)
    }

    private func fileChanged(since blob: String?) async throws -> Bool {
        do {
            return try await content(at: branch)?.sha != blob
        } catch {
            try Task.checkCancellation()
            return false
        }
    }

    private struct GitObject: Decodable {
        let sha: String
    }

    private struct BranchReference: Decodable {
        let object: GitObject
    }

    private struct FileUpdate: Decodable {
        let content: GitObject
        let commit: GitObject
    }

    private struct CommitEntry: Decodable {
        let sha: String
        let commit: Commit

        struct Commit: Decodable {
            let committer: Committer
        }

        struct Committer: Decodable {
            let date: Date
        }
    }
}
