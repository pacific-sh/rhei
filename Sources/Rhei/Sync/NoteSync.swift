import Foundation
import Observation
import RheiGitHub
import RheiNote
import RheiSync

/// Keeps the note saved: in its file while it is typed, as a version on
/// every save, and in the connected repository.
@MainActor @Observable
final class NoteSync {
    private static let draftWriteDelay: Duration = .milliseconds(400)

    let github = GitHubAccount()
    private(set) var errorMessage: String?
    private(set) var isChangingRepository = false

    private let note: Note
    private let queue = SyncQueue()
    private var delayedDraftWrite: Task<Void, Never>?

    /// The syncer works off the main thread, so the window reads the
    /// checkpoint it last reported.
    private var connection: (syncer: Syncer, checkpoint: Checkpoint)?

    var connectedRepository: String? { connection?.checkpoint.repository }
    var lastSynced: Date? { connection?.checkpoint.lastSynced }
    var hasUnsentChanges: Bool { connection.map { $0.checkpoint.baseText != note.text } ?? false }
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
        guard note.isLoaded, !isSyncing, let syncer = connection?.syncer else { return }

        let pull = runQueued {
            self.record(try await syncer.pull(localText: self.note.text), from: syncer)
        }

        _ = await pull.result
    }

    func restoreConnection(to remote: any NoteRemote, at checkpoint: Checkpoint) {
        connection = (makeSyncer(remote: remote, checkpoint: checkpoint), checkpoint)
    }

    func connect(to repository: GitHubAPI.Repository) async throws {
        guard repository.fullName != connectedRepository else { return }

        try await switchRepository { repository }
    }

    func createRepositoryAndConnect(named name: String) async throws {
        try await switchRepository {
            try await self.github.createRepository(name)
        }
    }

    func switchRepository(
        to chooseRepository: @escaping @MainActor () async throws -> GitHubAPI.Repository
    ) async throws {
        let switching = runQueued {
            guard self.note.isLoaded else { throw CancellationError() }

            self.isChangingRepository = true

            defer { self.isChangingRepository = false }

            // The outgoing draft must be safe before any incoming note replaces it.
            try await self.saveCurrentVersion()

            let repository = try await chooseRepository()
            let remote = try await self.github.note(in: repository)
            let newSyncer = self.makeSyncer(remote: remote, checkpoint: remote.checkpointBeforeFirstSync)
            let outcome = try await newSyncer.connect(localText: self.note.text)

            self.record(outcome, from: newSyncer)
        }

        try await switching.value
    }

    /// Logging in again goes on syncing from the last checkpoint, which a
    /// logout or a revoked token leaves on the disk.
    func logIn(with code: DeviceLogin.Code) async throws {
        try await github.signIn(with: code)
        await reconnectToLastRepository()
    }

    func logOut() async throws {
        let loggingOut = runQueued {
            self.forgetLogin()
        }

        try await loggingOut.value
    }

    func loadRepositories() async throws {
        do {
            try await github.loadRepositories()
        } catch {
            forgetLoginIfRevoked(by: error)

            throw error
        }
    }

    private func reconnectToLastRepository() async {
        do {
            guard let lastCheckpoint = try note.folder.readCheckpoint() else { return }

            let lastRepository = GitHubAPI.Repository(
                fullName: lastCheckpoint.repository, defaultBranch: lastCheckpoint.branch
            )

            try await connect(to: lastRepository)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func forgetLoginIfRevoked(by error: any Error) {
        guard let rejection = error as? GitHubError, rejection.isLoginRevoked else { return }

        forgetLogin()
    }

    private func forgetLogin() {
        connection = nil
        github.signOut()
    }

    private func reconnectToSavedRepository() throws {
        github.restoreSavedLogin()

        guard let api = github.api, let savedCheckpoint = try note.folder.readCheckpoint() else { return }

        restoreConnection(to: GitHubNote(api: api, checkpoint: savedCheckpoint), at: savedCheckpoint)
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

        if let syncer = connection?.syncer {
            record(try await syncer.push(localText: snapshot), from: syncer)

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
                self.forgetLoginIfRevoked(by: error)

                throw error
            }
        }
    }

    private func makeSyncer(remote: any NoteRemote, checkpoint: Checkpoint) -> Syncer {
        let writeDraft: Syncer.DraftWriter = { @MainActor [weak self] draftAtStart, mergedNote in
            guard let self else { throw CancellationError() }

            try adopt(mergedNote, keepingTypingSince: draftAtStart, syncedWith: checkpoint)
        }

        return Syncer(folder: note.folder, remote: remote, checkpoint: checkpoint, writeDraft: writeDraft)
    }

    private func adopt(
        _ mergedNote: String, keepingTypingSince draftAtStart: String, syncedWith syncerCheckpoint: Checkpoint
    ) throws {
        let comesFromAnotherRepository = connection.map { !$0.checkpoint.hasSameRemote(as: syncerCheckpoint) } ?? false

        if comesFromAnotherRepository {
            // The syncer has already taken the old repository's checkpoint off the disk.
            connection = nil
        }

        let noteWithTypingSince = LineMerge.merge(base: draftAtStart, ours: note.text, theirs: mergedNote)

        try note.folder.writeNote(noteWithTypingSince)
        note.replaceText(with: noteWithTypingSince)
    }

    private func record(_ outcome: Syncer.Outcome, from syncer: Syncer) {
        connection = (syncer, outcome.checkpoint)

        if let exchangedHistory = outcome.history {
            note.replaceHistory(with: exchangedHistory)
        }
    }
}
