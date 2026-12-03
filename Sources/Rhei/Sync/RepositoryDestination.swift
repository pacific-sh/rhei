import RheiSync

/// A repository to sync with, ready to connect to.
struct RepositoryDestination {
    let remote: any NoteRemote
    let state: SyncState
    /// The commit this device's git history was sent as, when it was.
    var importedCommit: String?
}
