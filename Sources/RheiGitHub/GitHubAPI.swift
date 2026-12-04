import Foundation
import RheiSync

public struct GitHubAPI: Sendable {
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

    public let token: String

    private let transport: Transport

    public init(token: String) {
        self.init(token: token) { request in
            try await URLSession.shared.data(for: request)
        }
    }

    init(token: String, transport: @escaping Transport) {
        self.token = token
        self.transport = transport
    }

    func send(
        _ path: String,
        method: Method = .get,
        query: [String: String] = [:],
        body: (any Encodable)? = nil,
        headers: [String: String] = [:],
        acceptingStatuses expectedFailures: Set<Int> = []
    ) async throws -> Response {
        var request = URLRequest(url: try url(path, query: query))
        request.httpMethod = method.rawValue
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }

        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, urlResponse) = try await transport(request)

        guard let httpResponse = urlResponse as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        let status = httpResponse.statusCode
        let isSuccess = (200..<300).contains(status)
        let isNotModified = status == 304

        guard isSuccess || isNotModified || expectedFailures.contains(status) else {
            throw refusal(status: status, data: data)
        }

        return Response(data: data, status: status, etag: httpResponse.value(forHTTPHeaderField: "ETag"))
    }

    private func refusal(status: Int, data: Data) -> RemoteError {
        let badCredentials = 401

        return switch status {
        case badCredentials: .loginRevoked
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
