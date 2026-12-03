import Foundation

/// Signing in with a code typed on github.com: the same on the Mac and the
/// iPhone, and no secret in the app.
public enum DeviceLogin {
    public static let clientID = "Ov23liVhbwqsHdFOYD0L"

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
        case token(String)
        case pending
        case slowDown
        case failed(String)
    }

    private static let slowDownStep = 5

    public static func start() async throws -> Code {
        let reply = try await post(
            "https://github.com/login/device/code",
            ["client_id": clientID, "scope": "repo"]
        )

        return try code(from: reply)
    }

    public static func waitForToken(_ code: Code) async throws -> String {
        var pollingInterval = code.pollingInterval

        while true {
            try await Task.sleep(for: .seconds(pollingInterval))

            let reply = try await post("https://github.com/login/oauth/access_token", [
                "client_id": clientID,
                "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])

            switch answer(from: reply) {
            case .token(let token):
                return token

            case .pending:
                continue

            case .slowDown:
                pollingInterval += slowDownStep

            case .failed(let message):
                throw Failure(message: message)
            }
        }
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
            let error: String?
            let errorDescription: String?
        }

        let decoded = try? JSONDecoder.github.decode(Reply.self, from: reply)

        if let token = decoded?.accessToken {
            return .token(token)
        }

        return switch decoded?.error {
        case "authorization_pending": .pending
        case "slow_down": .slowDown
        default: .failed(decoded?.errorDescription ?? "Sign-in was not completed")
        }
    }

    private static func post(_ address: String, _ fields: [String: String]) async throws -> Data {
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

        let (reply, _) = try await URLSession.shared.data(for: request)

        return reply
    }
}
