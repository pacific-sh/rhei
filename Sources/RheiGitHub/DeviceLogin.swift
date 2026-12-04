import Foundation
import RheiSync

/// Signing in with a code typed on github.com: the same on the Mac and the
/// iPhone, and no secret in the app, not even to refresh the login.
public enum DeviceLogin {
    public struct Code: Sendable {
        public let userCode: String
        public let verificationURL: URL

        let deviceCode: String
        let pollingInterval: Int
    }

    public struct Failure: LocalizedError, Sendable {
        let message: String

        public var errorDescription: String? { message }
    }

    enum Answer: Equatable {
        case signedIn(Credentials)
        case pending
        case slowDown
        case failed(String)
    }

    private static let slowDownStep = 5

    public static func start() async throws -> Code {
        let reply = try await post(GitHubApp.deviceCodeURL, [
            "client_id": GitHubApp.clientID,
            "scope": GitHubApp.scope,
        ])

        return try code(from: reply)
    }

    public static func waitForCredentials(_ code: Code) async throws -> Credentials {
        var pollingInterval = code.pollingInterval

        while true {
            try await Task.sleep(for: .seconds(pollingInterval))

            let reply = try await post(GitHubApp.accessTokenURL, [
                "client_id": GitHubApp.clientID,
                "device_code": code.deviceCode,
                "grant_type": GitHubApp.deviceCodeGrantType,
            ])

            switch answer(from: reply) {
            case .signedIn(let credentials):
                return credentials

            case .pending:
                continue

            case .slowDown:
                pollingInterval += slowDownStep

            case .failed(let message):
                throw Failure(message: message)
            }
        }
    }

    static func refresh(_ refreshToken: String, over transport: GitHubAPI.Transport) async throws -> Credentials {
        let request = try formRequest(GitHubApp.accessTokenURL, [
            "client_id": GitHubApp.clientID,
            "grant_type": GitHubApp.refreshTokenGrantType,
            "refresh_token": refreshToken,
        ])

        let (reply, response) = try await transport(request)
        let isAnswered = (response as? HTTPURLResponse)?.statusCode == 200

        guard isAnswered else {
            throw URLError(.badServerResponse)
        }

        guard case .signedIn(let renewed) = answer(from: reply) else {
            throw RemoteError.loginRevoked
        }

        return renewed
    }

    static func code(from reply: Data) throws -> Code {
        struct Reply: Decodable {
            let deviceCode: String
            let userCode: String
            let verificationUri: URL
            let interval: Int
        }

        let decoded = try JSONDecoder.github.decode(Reply.self, from: reply)

        return Code(
            userCode: decoded.userCode,
            verificationURL: decoded.verificationUri,
            deviceCode: decoded.deviceCode,
            pollingInterval: decoded.interval
        )
    }

    static func answer(from reply: Data) -> Answer {
        struct Reply: Decodable {
            let accessToken: String?
            let refreshToken: String?
            let error: String?
            let errorDescription: String?
        }

        let decoded = try? JSONDecoder.github.decode(Reply.self, from: reply)

        if let accessToken = decoded?.accessToken {
            return .signedIn(Credentials(accessToken: accessToken, refreshToken: decoded?.refreshToken))
        }

        return switch decoded?.error {
        case "authorization_pending": .pending
        case "slow_down": .slowDown
        default: .failed(decoded?.errorDescription ?? "Sign-in was not completed")
        }
    }

    private static func post(_ address: String, _ fields: [String: String]) async throws -> Data {
        let (reply, _) = try await URLSession.shared.data(for: try formRequest(address, fields))

        return reply
    }

    private static func formRequest(_ address: String, _ fields: [String: String]) throws -> URLRequest {
        guard let url = URL(string: address) else {
            throw URLError(.badURL)
        }

        var form = URLComponents()
        form.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        return request
    }
}
