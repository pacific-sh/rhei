import RheiNote

/// Where a sync arrives, before any of it is written down.
struct SyncChange: Sendable {
    let text: String
    let checkpoint: SyncState
    let versionsToRecord: [Version]
}
