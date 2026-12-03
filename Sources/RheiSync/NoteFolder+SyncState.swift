import RheiNote

extension NoteFolder {
    private static let stateFileName = "sync.json"

    public func readState() throws -> SyncState? {
        try readMetadata(SyncState.self, from: Self.stateFileName)
    }

    public func writeState(_ state: SyncState) throws {
        try writeMetadata(state, to: Self.stateFileName)
    }

    public func removeState() throws {
        try removeMetadata(Self.stateFileName)
    }
}
