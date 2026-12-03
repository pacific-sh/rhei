import Foundation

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

    public struct Failure: LocalizedError, Sendable {
        let message: String
        public var errorDescription: String? { message }
    }

    public static func start() async throws -> Code {
        try code(from: await post("https://github.com/login/device/code", ["client_id": clientID, "scope": "repo"]))
    }

    /// Waits until the code is entered on GitHub, then returns the token.
    public static func token(for code: Code) async throws -> String {
        var interval = code.interval
        while true {
            try await Task.sleep(for: .seconds(interval))
            let reply = try await post("https://github.com/login/oauth/access_token", [
                "client_id": clientID,
                "device_code": code.deviceCode,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])
            switch answer(from: reply) {
            case .token(let token): return token
            case .pending: continue
            case .slowDown: interval += 5
            case .failed(let message): throw Failure(message: message)
            }
        }
    }

    // MARK: GitHub's replies

    /// What GitHub answers while it waits for the code to be entered.
    enum Answer: Equatable {
        case token(String)
        case pending
        case slowDown
        case failed(String)
    }

    static func code(from reply: Data) throws -> Code {
        struct Response: Decodable {
            let deviceCode: String
            let userCode: String
            let verificationUri: URL
            let interval: Int
        }
        let response = try JSONDecoder.github.decode(Response.self, from: reply)
        return Code(
            userCode: response.userCode,
            verificationURL: response.verificationUri,
            deviceCode: response.deviceCode,
            interval: response.interval
        )
    }

    static func answer(from reply: Data) -> Answer {
        struct Response: Decodable {
            let accessToken: String?
            let error: String?
            let errorDescription: String?
        }
        let response = try? JSONDecoder.github.decode(Response.self, from: reply)
        if let token = response?.accessToken { return .token(token) }
        return switch response?.error {
        case "authorization_pending": .pending
        case "slow_down": .slowDown
        default: .failed(response?.errorDescription ?? "Sign-in was not completed")
        }
    }

    private static func post(_ url: String, _ fields: [String: String]) async throws -> Data {
        guard let url = URL(string: url) else { throw URLError(.badURL) }
        var form = URLComponents()
        form.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        return try await URLSession.shared.data(for: request).0
    }
}
