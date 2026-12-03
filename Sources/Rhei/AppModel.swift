import Foundation
import Observation
import RheiGitHub
import RheiNote
import RheiSync

@MainActor @Observable
final class AppModel {
    private static let draftWriteDelay: Duration = .milliseconds(400)

    private(set) var text = ""
    private(set) var history = History.empty
    private(set) var errorMessage: String?

    /// Nothing is written before the note has been read: a save before that
    /// would replace the note with an empty one.
    private(set) var isLoaded = false

    private(set) var pastVersion: Version?
    private(set) var isSearchOpen = false
    private(set) var searchQuery = ""
    private(set) var searchHits: [History.Hit] = []
    private(set) var editorCommand: EditorCommand?
    private(set) var pastEditorCommand: EditorCommand?

    let github = GitHubAccount()
    private(set) var isChangingRepository = false

    private let folder: NoteFolder
    private let syncQueue = SyncQueue()
    private var syncer: Syncer?
    private var checkpoint: SyncState?
    private var delayedDraftWrite: Task<Void, Never>?

    var isEditable: Bool { isLoaded && !isChangingRepository && pastVersion == nil }
    var pastDay: History.Day? { pastVersion.flatMap(history.day(of:)) }

    var connectedRepository: String? { checkpoint?.repository }
    var lastSynced: Date? { checkpoint?.lastSynced }
    var hasUnsentChanges: Bool { checkpoint.map { $0.baseText != text } ?? false }
    var isSyncing: Bool { syncQueue.isBusy }

    init(folder: NoteFolder = .standard) {
        self.folder = folder
    }

    // MARK: - Loading and saving

    func start() async {
        do {
            try await loadNote()
            try reconnectToSavedRepository()
            try await saveNow().value
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadNote() async throws {
        let note = try await folder.open()

        text = note.text
        history = note.history
        editorCommand = EditorCommand(.moveToEnd)
        isLoaded = true
    }

    func noteChanged(to newText: String) {
        guard isLoaded, !isChangingRepository, newText != text else { return }

        text = newText
        writeDraftWhenTypingPauses()
    }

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

    @discardableResult
    func saveNow() -> Task<Void, any Error> {
        runQueued(coalescingSaves: true) {
            try await self.saveCurrentVersion()
        }
    }

    private func writeDraftWhenTypingPauses() {
        delayedDraftWrite?.cancel()

        delayedDraftWrite = Task {
            do {
                try await Task.sleep(for: Self.draftWriteDelay)
            } catch {
                return
            }

            persistDraft()
        }
    }

    private func saveCurrentVersion() async throws {
        guard isLoaded else { return }

        let snapshot = text
        try folder.writeNote(snapshot)
        delayedDraftWrite?.cancel()

        if let syncer {
            record(try await syncer.push(localText: snapshot))

            return
        }

        let hasChangedSinceLastVersion = history.versions.last?.text != snapshot

        if hasChangedSinceLastVersion {
            replaceHistory(with: try await folder.saveLocalVersion(snapshot))
        }
    }

    // MARK: - Sync

    func pullRemoteChanges() async {
        guard isLoaded, !isSyncing, let syncer else { return }

        let pull = runQueued {
            self.record(try await syncer.pull(localText: self.text))
        }

        _ = await pull.result
    }

    func restoreConnection(_ remote: any NoteRemote, state: SyncState) {
        syncer = makeSyncer(remote: remote, state: state)
        checkpoint = state
    }

    private func reconnectToSavedRepository() throws {
        github.restoreSavedLogin()

        guard let api = github.api, let savedState = try folder.readState() else { return }

        restoreConnection(GitHubNote(api: api, state: savedState), state: savedState)
    }

    private func runQueued(
        coalescingSaves: Bool = false, _ work: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, any Error> {
        syncQueue.enqueue(coalescingSaves: coalescingSaves) {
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
        Syncer(folder: folder, remote: remote, state: state) { @MainActor [weak self] draftAtStart, mergedNote in
            guard let self else { throw CancellationError() }

            try adopt(mergedNote, keepingTypingSince: draftAtStart, syncedWith: state)
        }
    }

    private func adopt(
        _ mergedNote: String, keepingTypingSince draftAtStart: String, syncedWith syncerState: SyncState
    ) throws {
        let comesFromAnotherRepository = checkpoint.map { !$0.hasSameRemote(as: syncerState) } ?? false

        if comesFromAnotherRepository {
            // The syncer has already taken the old repository's checkpoint off the disk.
            syncer = nil
            checkpoint = nil
        }

        let noteWithTypingSince = LineMerge.merge(base: draftAtStart, ours: text, theirs: mergedNote)

        try folder.writeNote(noteWithTypingSince)
        text = noteWithTypingSince
    }

    private func record(_ outcome: Syncer.Outcome) {
        checkpoint = outcome.state

        if let exchangedHistory = outcome.history {
            replaceHistory(with: exchangedHistory)
        }
    }

    private func replaceHistory(with newHistory: History) {
        history = newHistory

        if let pastVersion, !newHistory.versions.contains(where: { $0.id == pastVersion.id }) {
            self.pastVersion = nil
        }

        if isSearchOpen {
            search(for: searchQuery)
        }
    }

    // MARK: - Time

    func show(_ version: Version) {
        guard version.id != pastVersion?.id else { return }

        pastVersion = version
        pastEditorCommand = nil
    }

    func returnToNow() {
        guard pastVersion != nil else { return }

        pastVersion = nil
        pastEditorCommand = nil
        editorCommand = EditorCommand(.focus)
    }

    @discardableResult
    func handleEscape() -> Bool {
        if isSearchOpen {
            closeSearch()

            return true
        }

        if pastVersion != nil {
            returnToNow()

            return true
        }

        return false
    }

    // MARK: - Search

    func openSearch() {
        search(for: "")
        isSearchOpen = true
    }

    func closeSearch() {
        isSearchOpen = false

        if pastVersion == nil {
            editorCommand = EditorCommand(.focus)
        }
    }

    func search(for query: String) {
        searchQuery = query
        searchHits = history.search(query, currentNote: text)
    }

    func open(_ hit: History.Hit) {
        isSearchOpen = false

        if hit.isInCurrentNote {
            returnToNow()

            if let selectLine = EditorCommand.selecting(hit.text, in: text) {
                editorCommand = selectLine
            }
        } else if let firstVersion = hit.firstVersion {
            show(firstVersion)
            pastEditorCommand = .selecting(hit.text, in: firstVersion.text)
        }
    }

    // MARK: - GitHub

    func connect(to repository: GitHubAPI.Repository) async throws {
        guard repository.fullName != connectedRepository else { return }

        try await switchRepository {
            try await self.destination(for: repository)
        }
    }

    func createRepositoryAndConnect(named name: String) async throws {
        try await switchRepository {
            let repository = try await self.github.createRepository(name)

            return try await self.destination(for: repository)
        }
    }

    func switchRepository(
        to makeDestination: @escaping @MainActor () async throws -> RepositoryDestination
    ) async throws {
        let switching = runQueued {
            guard self.isLoaded else { throw CancellationError() }

            self.isChangingRepository = true

            defer { self.isChangingRepository = false }

            // The outgoing draft must be safe before any incoming note replaces it.
            try await self.saveCurrentVersion()

            let destination = try await makeDestination()
            let newSyncer = self.makeSyncer(remote: destination.remote, state: destination.state)

            let outcome = try await newSyncer.connect(
                localText: self.text, importedCommit: destination.importedCommit
            )

            self.syncer = newSyncer
            self.record(outcome)
        }

        try await switching.value
    }

    func logOut() async throws {
        let loggingOut = runQueued {
            try self.folder.removeState()

            self.syncer = nil
            self.checkpoint = nil
            self.github.signOut()
        }

        try await loggingOut.value
    }

    private func destination(for repository: GitHubAPI.Repository) async throws -> RepositoryDestination {
        let historyKeptInGit = syncer == nil ? folder.gitRepository : nil

        return try await github.destination(for: repository, importingHistoryFrom: historyKeptInGit)
    }
}
