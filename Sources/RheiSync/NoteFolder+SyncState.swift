import RheiNote

/// Where sync stands is kept beside the note, in `.rhei/sync.json`.
extension NoteFolder {
    private static let stateFile = "sync.json"

    /// nil when no repository is connected.
    public func readState() throws -> SyncState? {
        try readMetadata(SyncState.self, from: Self.stateFile)
    }

    public func writeState(_ state: SyncState) throws {
        try writeMetadata(state, to: Self.stateFile)
    }

    public func removeState() throws {
        try removeMetadata(Self.stateFile)
    }
}
