import Foundation

public struct RemoteMoved: LocalizedError {
    public init() {}

    public var errorDescription: String? {
        "The remote note changed during sync. Save again to merge the latest edits."
    }
}
