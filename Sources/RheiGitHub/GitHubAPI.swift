import Foundation
import RheiSync

public actor GitHubAPI {
    public typealias CredentialsSaver = @Sendable (Credentials) throws -> Void
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    enum Method: String {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
    }

    struct Response {
        let data: Data
        let status: Int
        let etag: String?

        func decoded<Value: Decodable>(as type: Value.Type = Value.self) throws -> Value {
            try JSONDecoder.github.decode(type, from: data)
        }
    }

    private static let badCredentials = 401

    private var credentials: Credentials
    private var renewal: Task<Credentials, any Error>?

    private let saveRenewed: CredentialsSaver
    private let transport: Transport

    public init(credentials: Credentials, saveRenewed: @escaping CredentialsSaver) {
        self.init(credentials: credentials, saveRenewed: saveRenewed) { request in
            try await URLSession.shared.data(for: request)
        }
    }

    init(
        credentials: Credentials,
        saveRenewed: @escaping CredentialsSaver = { _ in },
        transport: @escaping Transport
    ) {
        self.credentials = credentials
        self.saveRenewed = saveRenewed
        self.transport = transport
    }

    func send(
        _ path: String,
        method: Method = .get,
        query: [String: String] = [:],
        body: (any Encodable & Sendable)? = nil,
        headers: [String: String] = [:],
        acceptingStatuses expectedFailures: Set<Int> = []
    ) async throws -> Response {
        var request = URLRequest(url: try url(path, query: query))
        request.httpMethod = method.rawValue
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }

        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let sentCredentials = credentials
        var (data, httpResponse) = try await exchange(request, signedWith: sentCredentials)
        let tokenHasExpired = httpResponse.statusCode == Self.badCredentials

        if tokenHasExpired {
            let renewed = try await renewed(replacing: sentCredentials)

            (data, httpResponse) = try await exchange(request, signedWith: renewed)
        }

        let status = httpResponse.statusCode
        let isSuccess = (200..<300).contains(status)
        let isNotModified = status == 304

        guard isSuccess || isNotModified || expectedFailures.contains(status) else {
            throw refusal(status: status, data: data)
        }

        return Response(data: data, status: status, etag: httpResponse.value(forHTTPHeaderField: "ETag"))
    }

    private func exchange(
        _ request: URLRequest, signedWith credentials: Credentials
    ) async throws -> (Data, HTTPURLResponse) {
        var signedRequest = request
        signedRequest.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await transport(signedRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        return (data, httpResponse)
    }

    /// GitHub takes each refresh token once: requests that find the access
    /// token expired together wait for one renewal, and the next launch
    /// starts from the credentials it saved.
    private func renewed(replacing expired: Credentials) async throws -> Credentials {
        let isAlreadyRenewed = credentials != expired

        if isAlreadyRenewed {
            return credentials
        }

        if let renewal {
            return try await renewal.value
        }

        guard let refreshToken = expired.refreshToken else {
            throw RemoteError.loginRevoked
        }

        let renewal = Task { [transport] in try await DeviceLogin.refresh(refreshToken, over: transport) }
        self.renewal = renewal

        defer { self.renewal = nil }

        credentials = try await renewal.value
        try saveRenewed(credentials)

        return credentials
    }

    private func refusal(status: Int, data: Data) -> RemoteError {
        switch status {
        case Self.badCredentials: .loginRevoked
        default: .other(status: status, message: failureMessage(in: data, status: status))
        }
    }

    private func failureMessage(in data: Data, status: Int) -> String {
        struct Failure: Decodable {
            let message: String
        }

        let failure = try? JSONDecoder.github.decode(Failure.self, from: data)

        return failure?.message ?? HTTPURLResponse.localizedString(forStatusCode: status)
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

        guard let url = components.url else {
            throw URLError(.badURL)
        }

        return url
    }
}
