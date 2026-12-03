import Foundation

public struct GitHubError: LocalizedError, Sendable {
    public let status: Int
    public let message: String

    public var errorDescription: String? {
        "GitHub: \(message) (\(status))"
    }
}
