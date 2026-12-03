import Foundation

public struct GitHubError: LocalizedError, Sendable {
    public let status: Int
    public let message: String
    public var errorDescription: String? { "GitHub: \(message) (\(status))" }
}

/// The few GitHub REST calls Rhei needs, over URLSession. Same on the Mac
/// and the iPhone.
public struct GitHubAPI: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public let token: String
    private let transport: Transport

    public init(token: String) {
        self.init(token: token) { try await URLSession.shared.data(for: $0) }
    }

    init(token: String, transport: @escaping Transport) {
        self.token = token
        self.transport = transport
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
    }

    public func user() async throws -> User {
        try await send("/user").decoded()
    }

    /// Repositories the signed-in user owns, most recently updated first.
    public func repositories() async throws -> [Repository] {
        let query = ["affiliation": "owner", "sort": "updated", "per_page": "100"]
        return try await send("/user/repos", query: query).decoded()
    }

    public func createPrivateRepository(_ name: String) async throws -> Repository {
        struct NewRepository: Encodable {
            let name: String
            let `private` = true
            let description = "Notes written in Rhei"
        }
        return try await send("/user/repos", method: .post, body: NewRepository(name: name)).decoded()
    }

    // MARK: Requests

    enum Method: String {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
    }

    struct Response {
        let data: Data
        let status: Int
        let etag: String?

        func decoded<T: Decodable>(as type: T.Type = T.self) throws -> T {
            try JSONDecoder.github.decode(type, from: data)
        }
    }

    /// Throws `GitHubError` unless the status is 2xx, 304 or one of `accepting`.
    func send(
        _ path: String,
        method: Method = .get,
        query: [String: String] = [:],
        body: (any Encodable)? = nil,
        headers: [String: String] = [:],
        accepting: Set<Int> = []
    ) async throws -> Response {
        var request = URLRequest(url: try url(path, query: query))
        request.httpMethod = method.rawValue
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let status = http.statusCode
        guard (200..<300).contains(status) || status == 304 || accepting.contains(status) else {
            struct Failure: Decodable { let message: String }
            let message = (try? JSONDecoder.github.decode(Failure.self, from: data))?.message
            throw GitHubError(
                status: status, message: message ?? HTTPURLResponse.localizedString(forStatusCode: status)
            )
        }
        return Response(data: data, status: status, etag: http.value(forHTTPHeaderField: "ETag"))
    }

    private func url(_ path: String, query: [String: String]) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.github.com"
        components.path = path
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            // URLComponents leaves "+" as it is, and GitHub reads that as a space.
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else { throw URLError(.badURL) }
        return url
    }
}

extension JSONDecoder {
    /// GitHub's JSON: snake_case keys and ISO 8601 dates.
    static let github: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
