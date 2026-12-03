public enum RemoteHead: Sendable, Equatable {
    case empty
    case unchanged
    case at(commit: String, etag: String?)
}
