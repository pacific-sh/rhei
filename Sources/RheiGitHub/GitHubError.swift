import Foundation

public struct GitHubError: LocalizedError, Sendable {
    public let status: Int
    public let message: String

    /// The token was revoked, by hand or by GitHub keeping only an app's newest tokens.
    public var isLoginRevoked: Bool {
        status == 401
    }

    public var errorDescription: String? {
        if isLoginRevoked {
            return "GitHub no longer accepts this login. Log in again."
        }

        return "GitHub: \(message) (\(status))"
    }
}
