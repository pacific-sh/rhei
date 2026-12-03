import Foundation

/// The last version this device and the repository agreed on, which every
/// merge starts from. Saved as `sync.json`, so the names stay as they are.
public struct Checkpoint: Codable, Sendable, Equatable {
    /// "owner/name".
    public var repository: String
    public var branch: String

    public var baseCommit: String?
    public var baseBlob: String?
    public var baseText = ""
    public var etag: String?
    public var lastSynced: Date?

    public var authorName: String
    public var authorEmail: String

    public init(
        repository: String, branch: String, authorName: String = "Rhei", authorEmail: String = "rhei@localhost"
    ) {
        self.repository = repository
        self.branch = branch
        self.authorName = authorName
        self.authorEmail = authorEmail
    }

    public func hasSameRemote(as other: Checkpoint) -> Bool {
        repository == other.repository && branch == other.branch
    }

    func agreeing(on file: RemoteFile?, at commit: String, etag: String?) -> Checkpoint {
        var agreed = self
        agreed.baseCommit = commit
        agreed.baseBlob = file?.blob
        agreed.baseText = file?.text ?? ""
        agreed.etag = etag
        agreed.lastSynced = .now

        return agreed
    }
}
