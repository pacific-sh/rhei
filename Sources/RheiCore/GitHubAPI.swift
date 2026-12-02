import Foundation

public struct GitHubError: Error, LocalizedError, Sendable {
    public let status: Int
    public let message: String
    public var errorDescription: String? { "GitHub: \(message) (\(status))" }
}

/// The few GitHub REST calls Rhei needs, over URLSession. Same on the Mac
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
        public var id: String { fullName }
        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
            case defaultBranch = "default_branch"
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
        let body: [String: Any] = ["name": name, "private": true, "description": "Notes written in Rhei"]
        return try decode(Repository.self, from: try await send("POST", "/user/repos", json: body).data)
    }

    // MARK: Requests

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
