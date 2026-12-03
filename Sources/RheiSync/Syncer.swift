import Foundation
import RheiNote

/// A checkpoint is written only after the network operation succeeds, the
/// versions are on disk, and the editor has saved the merged draft. A failed
/// operation leaves the last agreed text for the next merge to start from.
public actor Syncer {
    public typealias DraftWriter = @Sendable (_ draftAtStart: String, _ mergedNote: String) async throws -> Void

    public struct Outcome: Sendable {
        public let text: String
        public let state: SyncState
        /// nil when no version was sent or received.
        public let history: History?
    }

    public private(set) var state: SyncState

    private let folder: NoteFolder
    private let remote: any NoteRemote
    private let writeDraft: DraftWriter
    private var isRunning = false

    private var exchange: RemoteExchange {
        RemoteExchange(remote: remote, state: state, folder: folder)
    }

    /// A live editor passes `writeDraft` to keep what was typed while the
    /// sync ran; without one the merged note goes straight to the folder.
    public init(folder: NoteFolder, remote: any NoteRemote, state: SyncState, writeDraft: DraftWriter? = nil) {
        self.folder = folder
        self.remote = remote
        self.state = state
        self.writeDraft = writeDraft ?? { _, mergedNote in try folder.writeNote(mergedNote) }
    }

    public func connect(localText: String, importedCommit: String? = nil) async throws -> Outcome {
        try beginExclusiveRun()

        defer { isRunning = false }

        let change = try await retryingOnceIfRemoteMoved {
            try await exchange.opening(draft: localText, importedCommit: importedCommit)
        }

        let previousState = try folder.readState()

        return try await persist(change, draftAtStart: localText, replacing: previousState)
    }

    public func pull(localText: String) async throws -> Outcome {
        try beginExclusiveRun()

        defer { isRunning = false }

        guard let incomingChange = try await incomingChange(to: localText) else {
            return outcomeWithoutExchange(of: localText)
        }

        return try await persist(incomingChange, draftAtStart: localText)
    }

    public func push(localText: String) async throws -> Outcome {
        try beginExclusiveRun()

        defer { isRunning = false }

        let change = try await retryingOnceIfRemoteMoved { () -> SyncChange? in
            let incomingChange = try await incomingChange(to: localText)
            let note = incomingChange?.text ?? localText
            let checkpoint = incomingChange?.checkpoint ?? state
            let repositoryAlreadyHasNote = checkpoint.baseCommit != nil && note == checkpoint.baseText

            if repositoryAlreadyHasNote {
                return incomingChange
            }

            return try await exchange.upload(
                note, replacing: checkpoint.baseBlob, after: incomingChange?.versionsToRecord ?? []
            )
        }

        guard let change else {
            return outcomeWithoutExchange(of: localText)
        }

        return try await persist(change, draftAtStart: localText)
    }

    private func incomingChange(to draft: String) async throws -> SyncChange? {
        switch try await exchange.incoming(mergedInto: draft) {
        case .nothing:
            return nil

        case .nothingNew(let etag):
            try rememberEtag(etag)

            return nil

        case .change(let change):
            return change
        }
    }

    private func rememberEtag(_ etag: String?) throws {
        guard etag != state.etag else { return }

        var stateWithEtag = state
        stateWithEtag.etag = etag

        try folder.writeState(stateWithEtag)
        state = stateWithEtag
    }

    private func persist(
        _ change: SyncChange, draftAtStart: String, replacing previousState: SyncState? = nil
    ) async throws -> Outcome {
        let versions = try folder.appendHistory(change.versionsToRecord)
        let isSwitchingRepository = previousState.map { !$0.hasSameRemote(as: change.checkpoint) } ?? false

        if isSwitchingRepository {
            // A crash from here on must never pair the new draft with the old repository.
            try folder.removeState()
        }

        try await writeDraft(draftAtStart, change.text)
        try folder.writeState(change.checkpoint)
        state = change.checkpoint

        return Outcome(text: change.text, state: state, history: History(versions: versions))
    }

    private func outcomeWithoutExchange(of text: String) -> Outcome {
        Outcome(text: text, state: state, history: nil)
    }

    private func beginExclusiveRun() throws {
        guard !isRunning else { throw SyncError.alreadyRunning }

        isRunning = true
    }

    private func retryingOnceIfRemoteMoved<Result: Sendable>(
        _ attempt: () async throws -> Result
    ) async throws -> Result {
        do {
            return try await attempt()
        } catch is RemoteMoved {
            try Task.checkCancellation()

            return try await attempt()
        }
    }
}
