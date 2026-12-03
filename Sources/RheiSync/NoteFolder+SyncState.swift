import RheiNote

extension NoteFolder {
    private static let stateFileName = "sync.json"

    public func readState() throws -> SyncState? {
        try metadata.read(SyncState.self, from: Self.stateFileName)
    }

    public func writeState(_ state: SyncState) throws {
        try metadata.write(state, to: Self.stateFileName)
    }

    public func removeState() throws {
        try metadata.remove(Self.stateFileName)
    }
}
