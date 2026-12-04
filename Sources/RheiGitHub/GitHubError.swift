import Foundation

/// How GitHub turned a request down. A refusal Rhei acts on has its own
/// case; any other keeps GitHub's status and message.
public enum GitHubError: LocalizedError, Sendable, Equatable {
    /// The token was revoked: by hand, or by GitHub keeping only an app's newest tokens.
    case loginRevoked
    case other(status: Int, message: String)

    init(status: Int, message: String) {
        self = switch status {
        case 401: .loginRevoked
        default: .other(status: status, message: message)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .loginRevoked:
            "GitHub no longer accepts this login. Log in again."

        case .other(let status, let message):
            "GitHub: \(message) (\(status))"
        }
    }
}
