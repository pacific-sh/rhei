import RheiNote

extension NoteFolder {
    private static let checkpointFileName = "sync.json"

    public func readCheckpoint() throws -> Checkpoint? {
        try metadata.read(Checkpoint.self, from: Self.checkpointFileName)
    }

    public func writeCheckpoint(_ checkpoint: Checkpoint) throws {
        try metadata.write(checkpoint, to: Self.checkpointFileName)
    }

    public func removeCheckpoint() throws {
        try metadata.remove(Self.checkpointFileName)
    }
}
