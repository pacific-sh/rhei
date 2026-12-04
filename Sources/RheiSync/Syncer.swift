import Foundation
import RheiNote

/// A checkpoint is written only after the network operation succeeds, the
/// versions are on disk, and the editor has saved the merged draft. A failed
/// operation leaves the last agreed text for the next merge to start from.
///
/// Nothing here keeps two operations apart: the caller runs them one at a time.
public actor Syncer {
    public typealias DraftWriter = @Sendable (_ draftAtStart: String, _ mergedNote: String) async throws -> Void

    public struct Outcome: Sendable {
        public let text: String
        public let checkpoint: Checkpoint
        /// nil when no version was sent or received.
        public let history: History?
    }

    public private(set) var checkpoint: Checkpoint

    private let folder: NoteFolder
    private let remote: any NoteRemote
    private let writeDraft: DraftWriter

    private var exchange: RemoteExchange {
        RemoteExchange(remote: remote, checkpoint: checkpoint, folder: folder)
    }

    /// A live editor passes `writeDraft` to keep what was typed while the
    /// sync ran; without one the merged note goes straight to the folder.
    public init(
        folder: NoteFolder, remote: any NoteRemote, checkpoint: Checkpoint, writeDraft: DraftWriter? = nil
    ) {
        self.folder = folder
        self.remote = remote
        self.checkpoint = checkpoint
        self.writeDraft = writeDraft ?? { _, mergedNote in try folder.writeNote(mergedNote) }
    }

    public func connect(localText: String) async throws -> Outcome {
        let previousCheckpoint = try folder.readCheckpoint()

        if let previousCheckpoint, previousCheckpoint.hasSameRemote(as: checkpoint) {
            return try await resume(from: previousCheckpoint, localText: localText)
        }

        let change = try await retryingOnceIfRemoteMoved {
            try await exchange.opening(draft: localText)
        }

        return try await persist(change, draftAtStart: localText, replacing: previousCheckpoint)
    }

    public func pull(localText: String) async throws -> Outcome {
        guard let incomingChange = try await incomingChange(to: localText) else {
            return outcomeWithoutExchange(of: localText)
        }

        return try await persist(incomingChange, draftAtStart: localText)
    }

    public func push(localText: String) async throws -> Outcome {
        let change = try await retryingOnceIfRemoteMoved { () -> SyncChange? in
            let incomingChange = try await incomingChange(to: localText)
            let note = incomingChange?.text ?? localText
            let latestCheckpoint = incomingChange?.checkpoint ?? checkpoint
            let repositoryAlreadyHasNote = latestCheckpoint.baseCommit != nil && note == latestCheckpoint.baseText

            if repositoryAlreadyHasNote {
                return incomingChange
            }

            return try await exchange.upload(
                note, replacing: latestCheckpoint.baseBlob, after: incomingChange?.versionsToRecord ?? []
            )
        }

        guard let change else {
            return outcomeWithoutExchange(of: localText)
        }

        return try await persist(change, draftAtStart: localText)
    }

    /// This device and the repository already agreed on a version, so what
    /// was typed since is merged with the repository's note, not replaced by it.
    private func resume(from agreedCheckpoint: Checkpoint, localText: String) async throws -> Outcome {
        var agreedWithCurrentAuthor = agreedCheckpoint
        agreedWithCurrentAuthor.authorName = checkpoint.authorName
        agreedWithCurrentAuthor.authorEmail = checkpoint.authorEmail

        checkpoint = agreedWithCurrentAuthor

        return try await push(localText: localText)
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
        guard etag != checkpoint.etag else { return }

        var checkpointWithEtag = checkpoint
        checkpointWithEtag.etag = etag

        try folder.writeCheckpoint(checkpointWithEtag)
        checkpoint = checkpointWithEtag
    }

    private func persist(
        _ change: SyncChange, draftAtStart: String, replacing previousCheckpoint: Checkpoint? = nil
    ) async throws -> Outcome {
        let versions = try folder.appendHistory(change.versionsToRecord)
        let isSwitchingRepository = previousCheckpoint.map { !$0.hasSameRemote(as: change.checkpoint) } ?? false

        if isSwitchingRepository {
            // A crash from here on must never pair the new draft with the old repository.
            try folder.removeCheckpoint()
        }

        try await writeDraft(draftAtStart, change.text)
        try folder.writeCheckpoint(change.checkpoint)
        checkpoint = change.checkpoint

        return Outcome(text: change.text, checkpoint: checkpoint, history: History(versions: versions))
    }

    private func outcomeWithoutExchange(of text: String) -> Outcome {
        Outcome(text: text, checkpoint: checkpoint, history: nil)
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
