import Foundation
import Security

public struct GitHubError: Error, LocalizedError, Sendable {
    public let status: Int
    public let message: String
    public var errorDescription: String? { "GitHub: \(message) (\(status))" }
}

/// The few GitHub REST calls Trope needs, over URLSession. Same on the Mac
/// and the iPhone.
public struct GitHubAPI: Sendable {
    public let token: String

    public init(token: String) {
        self.token = token
    }

    public struct User: Decodable, Sendable {
        public let login: String
        public let id: Int
        public let name: String?
        /// The address GitHub keeps private for commits.
        public var email: String { "\(id)+\(login)@users.noreply.github.com" }
    }

    public struct Repository: Decodable, Sendable, Hashable, Identifiable {
        public let fullName: String
        public let defaultBranch: String
        public let isPrivate: Bool
        public var id: String { fullName }
        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
            case defaultBranch = "default_branch"
            case isPrivate = "private"
        }
    }

    public func user() async throws -> User {
        try decode(User.self, from: try await send("GET", "/user").data)
    }

    /// Nil when it does not exist (or the token can't see it).
    public func repository(_ fullName: String) async throws -> Repository? {
        let (data, response) = try await send("GET", "/repos/\(fullName)", allow: [404])
        return response.statusCode == 404 ? nil : try decode(Repository.self, from: data)
    }

    /// Repositories the signed-in user owns, most recently updated first.
    public func repositories() async throws -> [Repository] {
        try decode([Repository].self, from: try await send("GET", "/user/repos?affiliation=owner&sort=updated&per_page=100").data)
    }

    public func createPrivateRepository(_ name: String) async throws -> Repository {
        let body: [String: Any] = ["name": name, "private": true, "description": "Notes written in Trope"]
        return try decode(Repository.self, from: try await send("POST", "/user/repos", json: body).data)
    }

    // MARK: Requests

    @discardableResult
    func send(
        _ method: String,
        _ path: String,
        json: [String: Any]? = nil,
        headers: [String: String] = [:],
        allow: Set<Int> = []
    ) async throws -> (data: Data, response: HTTPURLResponse) {
        var request = URLRequest(url: URL(string: "https://api.github.com" + path)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as! HTTPURLResponse
        guard (200..<300).contains(http.statusCode) || http.statusCode == 304 || allow.contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw GitHubError(status: http.statusCode, message: message ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        return (data, http)
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}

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
            "message": "trope: \(stamp)",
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

/// Signing in with a code typed on github.com, which works the same on the
/// Mac and the iPhone and needs no secret in the app.
public enum DeviceLogin {
    public static let clientID = "Ov23liVhbwqsHdFOYD0L"

    public struct Code: Sendable {
        public let userCode: String
        public let verificationURL: URL
        let deviceCode: String
        let interval: Int
    }

    public static func start() async throws -> Code {
        struct Response: Decodable {
            let device_code: String
            let user_code: String
            let verification_uri: String
            let interval: Int
        }
        let response = try JSONDecoder().decode(Response.self, from: try await post(
            "https://github.com/login/device/code",
            ["client_id": clientID, "scope": "repo"]
        ))
        return Code(
            userCode: response.user_code,
            verificationURL: URL(string: response.verification_uri)!,
            deviceCode: response.device_code,
            interval: response.interval
        )
    }

    /// Waits until the code is entered on GitHub, then returns the token.
    public static func token(for code: Code) async throws -> String {
        var interval = code.interval
        while true {
            try await Task.sleep(for: .seconds(interval))
            let data = try await post("https://github.com/login/oauth/access_token", [
                "client_id": clientID,
                "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            if let token = json["access_token"] as? String { return token }
            switch json["error"] as? String {
            case "authorization_pending": continue
            case "slow_down": interval += 5
            default:
                throw GitHubError(status: 400, message: (json["error_description"] as? String) ?? "Sign-in was not completed")
            }
        }
    }

    private static func post(_ url: String, _ fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((components.percentEncodedQuery ?? "").utf8)
        return try await URLSession.shared.data(for: request).0
    }
}

/// The GitHub token, in the keychain. The app is signed with a stable
/// certificate, so a rebuilt Trope is still the same app to the keychain and
/// is not asked again. A token left in the old file is moved in once.
public enum TokenStore {
    private static let service = "app.trope.github"
    private static let account = "token"

    public static func load() -> String? {
        moveOldFile()
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)?.nilIfEmpty
    }

    public static func save(_ token: String) throws {
        SecItemDelete(baseQuery as CFDictionary)
        var item = baseQuery
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrLabel as String] = "Trope GitHub token"
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw GitHubError(status: Int(status), message: SecCopyErrorMessageString(status, nil) as String? ?? "Couldn't save to the keychain")
        }
    }

    public static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
        try? FileManager.default.removeItem(at: oldFile)
    }

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Before the keychain, the token lived in a file in Application Support.
    private static var oldFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Trope/github-token")
    }

    private static func moveOldFile() {
        guard let token = (try? String(contentsOf: oldFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
              (try? save(token)) != nil else { return }
        try? FileManager.default.removeItem(at: oldFile)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
