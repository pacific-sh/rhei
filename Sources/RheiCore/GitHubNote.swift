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

    /// For a device that already connected.
    public init(api: GitHubAPI, state: SyncState) {
        self.init(api: api, repository: state.repository, branch: state.branch, authorName: state.authorName, authorEmail: state.authorEmail)
    }

    private var escapedPath: String {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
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
            struct Ref: Decodable { struct Object: Decodable { let sha: String }; let object: Object }
            let ref = try api.decode(Ref.self, from: data)
            return .at(commit: ref.object.sha, etag: response.value(forHTTPHeaderField: "ETag"))
        }
    }

    public func file(at commit: String) async throws -> RemoteFile? {
        let (data, response) = try await api.send("GET", "/repos/\(repository)/contents/\(escapedPath)?ref=\(commit)", allow: [404])
        guard response.statusCode != 404 else { return nil }
        struct Content: Decodable { let sha: String; let content: String? }
        let content = try api.decode(Content.self, from: data)
        let base64 = (content.content ?? "").replacingOccurrences(of: "\n", with: "")
        let text = Data(base64Encoded: base64).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return RemoteFile(text: text, blob: content.sha)
    }

    public func commits(after commit: String?) async throws -> [RemoteCommit] {
        struct Item: Decodable {
            struct Commit: Decodable { struct Person: Decodable { let date: Date }; let committer: Person }
            let sha: String
            let commit: Commit
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var found: [RemoteCommit] = []
        for page in 1... {
            let (data, _) = try await api.send("GET", "/repos/\(repository)/commits?sha=\(branch)&path=\(escapedPath)&per_page=100&page=\(page)")
            let items = try decoder.decode([Item].self, from: data)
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
            "content": Data(text.utf8).base64EncodedString(),
            "committer": person,
            "author": person,
        ]
        if let blob { body["sha"] = blob }
        let (data, response) = try await api.send("PUT", "/repos/\(repository)/contents/\(escapedPath)", json: body, allow: [409, 422])
        // The note changed there since we read it (or appeared, when we thought it new).
        guard response.statusCode != 409, response.statusCode != 422 else { throw RemoteMoved() }
        struct Result: Decodable {
            struct Content: Decodable { let sha: String }
            struct Commit: Decodable { let sha: String }
            let content: Content
            let commit: Commit
        }
        let result = try api.decode(Result.self, from: data)
        return PushedCommit(commit: result.commit.sha, blob: result.content.sha, date: date)
    }
}
