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
