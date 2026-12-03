import Foundation
import Observation
import RheiCore

/// The note on screen and what happens to it: typing, saving, looking at
/// the past, search and sync.
@MainActor @Observable
final class AppModel {
    // MARK: The note and the screen

    /// The note now. The editor writes here on every keystroke.
    private(set) var text = ""
    private(set) var history = History.empty
    /// Nothing is written until the note has been read: saving before that
    /// would overwrite it with an empty one.
    private(set) var isLoaded = false
    /// What went wrong with the last save or sync, if anything did.
    private(set) var errorMessage: String?
    /// The past version on screen; nil for the note now, which is editable.
    private(set) var past: Version?
    private(set) var isSearchOpen = false
    private(set) var query = ""
    private(set) var hits: [History.Hit] = []
    private(set) var editorCommand: EditorCommand?
    private(set) var pastCommand: EditorCommand?

    var isEditable: Bool { isLoaded && !isChangingRepository && past == nil }
    var pastDay: History.Day? { past.flatMap(history.day(of:)) }

    // MARK: GitHub and sync

    let github = GitHubAccount()
    private(set) var isChangingRepository = false
    /// Present while connected to a repository.
    private var syncer: Syncer?
    /// Where the syncer stands, for Settings.
    private var checkpoint: SyncState?
    private let operations = SyncQueue()

    /// "owner/name" of the connected repository.
    var repository: String? { checkpoint?.repository }
    var lastSynced: Date? { checkpoint?.lastSynced }
    var hasUnsentChanges: Bool { checkpoint.map { $0.baseText != text } ?? false }
    var isSyncing: Bool { operations.isBusy }

    private let folder: NoteFolder
    /// Writes the file a moment after the last keystroke.
    private var pendingWrite: Task<Void, Never>?

    init(folder: NoteFolder = .standard) {
        self.folder = folder
    }

    // MARK: - Loading and saving

    /// At launch: reads the note, takes up the repository connected last
    /// time, and saves what changed while Rhei was closed.
    func start() async {
        do {
            try await loadNote()
            github.restore()
            if let api = github.api, let state = try folder.readState() {
                restoreConnection(GitHubNote(api: api, state: state), state: state)
            }
            try await saveNow().value
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadNote() async throws {
        try folder.prepare()
        try await folder.importGitHistory()
        history = try await folder.loadHistory()
        text = try folder.readNote()
        editorCommand = EditorCommand(.end)
        isLoaded = true
    }

    /// From the editor, on every change.
    func edited(_ newText: String) {
        guard isLoaded, !isChangingRepository, newText != text else { return }
        text = newText

        pendingWrite?.cancel()
        pendingWrite = Task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            persistDraft()
        }
    }

    /// Writes the note to its file, without saving a version. False when
    /// that failed.
    @discardableResult
    func persistDraft() -> Bool {
        guard isLoaded else { return true }
        do {
            try folder.writeNote(text)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Saves a version and, when connected, pushes it.
    @discardableResult
    func saveNow() -> Task<Void, any Error> {
        perform(save: true) { try await self.save() }
    }

    private func save() async throws {
        guard isLoaded else { return }
        let snapshot = text
        try folder.writeNote(snapshot)
        pendingWrite?.cancel()
        if let syncer {
            apply(try await syncer.push(localText: snapshot))
        } else if history.versions.last?.text != snapshot {
            let version = Version(id: "local-\(UUID().uuidString)", date: .now, text: snapshot)
            updateHistory(try await folder.saveVersion(version))
        }
    }

    // MARK: - Sync

    /// Looks for what other devices pushed. Never commits.
    func pull() async {
        guard isLoaded, !isSyncing, let syncer else { return }
        _ = await perform {
            self.apply(try await syncer.pull(localText: self.text))
        }.result
    }

    func restoreConnection(_ remote: any NoteRemote, state: SyncState) {
        syncer = makeSyncer(remote: remote, state: state)
        checkpoint = state
    }

    /// Queues `work` behind what is already running, and keeps whether it
    /// went well.
    private func perform(
        save: Bool = false, _ work: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, any Error> {
        operations.submit(save: save) {
            do {
                try await work()
                self.errorMessage = nil
            } catch {
                self.errorMessage = error.localizedDescription
                throw error
            }
        }
    }

    private func makeSyncer(remote: any NoteRemote, state: SyncState) -> Syncer {
        Syncer(folder: folder, remote: remote, state: state) { @MainActor [weak self] original, merged in
            guard let self else { throw CancellationError() }
            try adopt(merged, since: original, from: state)
        }
    }

    /// Takes in the note a sync merged, keeping what was typed since the sync
    /// started from `original`. `state` is where that syncer began.
    private func adopt(_ merged: String, since original: String, from state: SyncState) throws {
        if let checkpoint, !checkpoint.hasSameRemote(as: state) {
            // The syncer has taken the old repository's checkpoint off the
            // disk: this draft belongs to the new one.
            syncer = nil
            self.checkpoint = nil
        }
        let draft = LineMerge.merge(base: original, ours: text, theirs: merged)
        try folder.writeNote(draft)
        text = draft
    }

    private func apply(_ outcome: Syncer.Outcome) {
        checkpoint = outcome.state
        if let history = outcome.history { updateHistory(history) }
    }

    private func updateHistory(_ new: History) {
        history = new
        if let past, !new.versions.contains(where: { $0.id == past.id }) { self.past = nil }
        if isSearchOpen { setQuery(query) }
    }

    // MARK: - Time

    /// Shows a past version, read-only; nil returns to the note now.
    func show(_ version: Version?) {
        guard version?.id != past?.id else { return }
        past = version
        pastCommand = nil
        if version == nil { editorCommand = EditorCommand(.focus) }
    }

    /// Esc closes search, then returns to now. False when there was nothing
    /// to leave.
    @discardableResult
    func escape() -> Bool {
        if isSearchOpen {
            isSearchOpen = false
            if past == nil { editorCommand = EditorCommand(.focus) }
            return true
        }
        if past != nil {
            show(nil)
            return true
        }
        return false
    }

    // MARK: - Search

    func openSearch() {
        setQuery("")
        isSearchOpen = true
    }

    func setQuery(_ query: String) {
        self.query = query
        hits = history.search(query, current: text)
    }

    /// Lines in the note now are selected in the editor; older ones open the
    /// version they first appeared in.
    func open(_ hit: History.Hit) {
        isSearchOpen = false
        if hit.isCurrent {
            show(nil)
            if let select = EditorCommand.select(hit.text, in: text) { editorCommand = select }
        } else if let version = hit.first {
            show(version)
            pastCommand = .select(hit.text, in: version.text)
        }
    }

    // MARK: - GitHub

    func choose(_ repository: GitHubAPI.Repository) async throws {
        guard repository.fullName != self.repository else { return }
        try await changeRepository { try await self.destination(for: repository) }
    }

    func createRepository(_ name: String) async throws {
        try await changeRepository { try await self.destination(for: self.github.createRepository(name)) }
    }

    private func destination(for repository: GitHubAPI.Repository) async throws -> RepositoryDestination {
        // A folder an earlier Rhei kept in git sends that history along the
        // first time it connects.
        try await github.destination(for: repository, importing: syncer == nil ? folder.gitRepository : nil)
    }

    /// Sends the note to the repository it leaves, then connects to the one
    /// `destination` opens.
    func changeRepository(_ destination: @escaping @MainActor () async throws -> RepositoryDestination) async throws {
        try await perform {
            guard self.isLoaded else { throw CancellationError() }
            self.isChangingRepository = true
            defer { self.isChangingRepository = false }

            // The outgoing draft must be safe before any incoming note replaces it.
            try await self.save()
            let target = try await destination()
            let next = self.makeSyncer(remote: target.remote, state: target.state)
            let outcome = try await next.connect(localText: self.text, importedCommit: target.importedCommit)
            self.syncer = next
            self.apply(outcome)
        }.value
    }

    func logOut() async throws {
        try await perform {
            try self.folder.removeState()
            self.syncer = nil
            self.checkpoint = nil
            self.github.signOut()
        }.value
    }

    #if DEBUG
    // MARK: - Debug

    /// For a picture of Settings while connected, without signing in.
    func debugPretendConnected() {
        github.preview()
        var state = SyncState(repository: "esafev/notes", branch: "main")
        state.lastSynced = Date.now.addingTimeInterval(-120)
        state.baseText = text + "x"
        checkpoint = state
    }
    #endif
}

extension NoteFolder {
    /// `~/Rhei`.
    static var standard: NoteFolder {
        #if DEBUG
        if let root = Debug.folder { return NoteFolder(root: root) }
        #endif
        return NoteFolder(root: FileManager.default.homeDirectoryForCurrentUser.appending(path: "Rhei"))
    }
}
