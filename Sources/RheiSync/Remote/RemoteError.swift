import Foundation

public enum RemoteError: LocalizedError, Sendable, Equatable {
    case loginRevoked
    case other(status: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .loginRevoked:
            "Log in again to keep syncing."

        case .other(let status, let message):
            "\(message) (\(status))"
        }
    }
}
