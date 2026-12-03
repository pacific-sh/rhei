import Foundation
import Observation
import RheiGitHub
import RheiNote
import RheiSync

/// Keeps the note saved: in its file while it is typed, as a version on
/// every save, and in the connected repository.
@MainActor @Observable
final class NoteStore {
    private static let draftWriteDelay: Duration = .milliseconds(400)

    let github = GitHubAccount()
    private(set) var errorMessage: String?
    private(set) var isChangingRepository = false

    private let note: Note
    private let queue = SyncQueue()
    private var syncer: Syncer?
    private var checkpoint: SyncState?
    private var delayedDraftWrite: Task<Void, Never>?

    var connectedRepository: String? { checkpoint?.repository }
    var lastSynced: Date? { checkpoint?.lastSynced }
    var hasUnsentChanges: Bool { checkpoint.map { $0.baseText != note.text } ?? false }
    var isSyncing: Bool { queue.isBusy }
    var isNoteLoaded: Bool { note.isLoaded }

    init(note: Note) {
        self.note = note
    }

    func start(whenLoaded showNote: () -> Void = {}) async {
        do {
            try await note.load()
            showNote()

            try reconnectToSavedRepository()
            try await saveNow().value
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func noteChanged(to newText: String) {
        guard note.isLoaded, !isChangingRepository, newText != note.text else { return }

        note.replaceText(with: newText)
        writeDraftWhenTypingPauses()
    }

    @discardableResult
    func persistDraft() -> Bool {
        guard note.isLoaded else { return true }

        do {
            try note.folder.writeNote(note.text)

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

    func pullRemoteChanges() async {
        guard note.isLoaded, !isSyncing, let syncer else { return }

        let pull = runQueued {
            self.record(try await syncer.pull(localText: self.note.text))
        }

        _ = await pull.result
    }

    func restoreConnection(_ remote: any NoteRemote, state: SyncState) {
        syncer = makeSyncer(remote: remote, state: state)
        checkpoint = state
    }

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
            guard self.note.isLoaded else { throw CancellationError() }

            self.isChangingRepository = true

            defer { self.isChangingRepository = false }

            // The outgoing draft must be safe before any incoming note replaces it.
            try await self.saveCurrentVersion()

            let destination = try await makeDestination()
            let newSyncer = self.makeSyncer(remote: destination.remote, state: destination.state)

            let outcome = try await newSyncer.connect(
                localText: self.note.text, importedCommit: destination.importedCommit
            )

            self.syncer = newSyncer
            self.record(outcome)
        }

        try await switching.value
    }

    func logOut() async throws {
        let loggingOut = runQueued {
            try self.note.folder.removeState()

            self.syncer = nil
            self.checkpoint = nil
            self.github.signOut()
        }

        try await loggingOut.value
    }

    private func reconnectToSavedRepository() throws {
        github.restoreSavedLogin()

        guard let api = github.api, let savedState = try note.folder.readState() else { return }

        restoreConnection(GitHubNote(api: api, state: savedState), state: savedState)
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
        guard note.isLoaded else { return }

        let snapshot = note.text
        try note.folder.writeNote(snapshot)
        delayedDraftWrite?.cancel()

        if let syncer {
            record(try await syncer.push(localText: snapshot))

            return
        }

        let hasChangedSinceLastVersion = note.history.versions.last?.text != snapshot

        if hasChangedSinceLastVersion {
            note.replaceHistory(with: try await note.folder.saveLocalVersion(snapshot))
        }
    }

    private func runQueued(
        coalescingSaves: Bool = false, _ work: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, any Error> {
        queue.enqueue(coalescingSaves: coalescingSaves) {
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
        Syncer(folder: note.folder, remote: remote, state: state) { @MainActor [weak self] draftAtStart, mergedNote in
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

        let noteWithTypingSince = LineMerge.merge(base: draftAtStart, ours: note.text, theirs: mergedNote)

        try note.folder.writeNote(noteWithTypingSince)
        note.replaceText(with: noteWithTypingSince)
    }

    private func record(_ outcome: Syncer.Outcome) {
        checkpoint = outcome.state

        if let exchangedHistory = outcome.history {
            note.replaceHistory(with: exchangedHistory)
        }
    }

    private func destination(for repository: GitHubAPI.Repository) async throws -> RepositoryDestination {
        let historyKeptInGit = syncer == nil ? note.folder.gitRepository : nil

        return try await github.destination(for: repository, importingHistoryFrom: historyKeptInGit)
    }
}
