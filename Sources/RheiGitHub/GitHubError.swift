import Foundation

public enum GitHubError: LocalizedError, Sendable, Equatable {
    case loginRevoked
    case other(status: Int, message: String)

    init(status: Int, message: String) {
        let badCredentials = 401

        self = switch status {
        case badCredentials: .loginRevoked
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
