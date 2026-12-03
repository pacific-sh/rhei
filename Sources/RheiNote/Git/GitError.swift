#if os(macOS)
import Foundation

public struct GitError: LocalizedError, Sendable {
    public let command: String
    public let output: String

    public var errorDescription: String? {
        output.isEmpty ? "git \(command) failed" : output
    }
}
#endif
