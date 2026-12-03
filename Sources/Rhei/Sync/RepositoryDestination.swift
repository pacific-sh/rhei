import RheiSync

struct RepositoryDestination {
    let remote: any NoteRemote
    let state: SyncState
    var importedCommit: String?
}
