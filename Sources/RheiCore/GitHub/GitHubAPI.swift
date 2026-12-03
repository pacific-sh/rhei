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

    private let load: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public init(token: String) {
        self.init(token: token) { try await URLSession.shared.data(for: $0) }
    }

    init(token: String, load: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) {
        self.token = token
        self.load = load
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
        public init(fullName: String, defaultBranch: String) {
            self.fullName = fullName
            self.defaultBranch = defaultBranch
        }

        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
            case defaultBranch = "default_branch"
        }
    }

    public func user() async throws -> User {
        try decode(User.self, from: try await send("GET", "/user").data)
    }

    /// Repositories the signed-in user owns, most recently updated first.
    public func repositories() async throws -> [Repository] {
        let query = ["affiliation": "owner", "sort": "updated", "per_page": "100"]
        return try decode([Repository].self, from: try await send("GET", "/user/repos", query: query).data)
    }

    public func createPrivateRepository(_ name: String) async throws -> Repository {
        let body: [String: Any] = ["name": name, "private": true, "description": "Notes written in Rhei"]
        return try decode(Repository.self, from: try await send("POST", "/user/repos", json: body).data)
    }

    // MARK: Requests

    func send(
        _ method: String,
        _ path: String,
        query: [String: String] = [:],
        json: [String: Any]? = nil,
        headers: [String: String] = [:],
        allow: Set<Int> = []
    ) async throws -> (data: Data, response: HTTPURLResponse) {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "api.github.com"
        url.path = path
        if !query.isEmpty {
            url.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let address = url.url else { throw URLError(.badURL) }
        var request = URLRequest(url: address)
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
        let (data, response) = try await load(request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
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
