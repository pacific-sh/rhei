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

    private struct Change {
        let text: String
        let checkpoint: SyncState
        let versionsToRecord: [Version]
    }

    private static let maximumConcurrentDownloads = 8

    public private(set) var state: SyncState

    private let folder: NoteFolder
    private let remote: any NoteRemote
    private let writeDraft: DraftWriter
    private var isRunning = false

    /// A live editor passes `writeDraft` to keep what was typed while the
    /// sync ran; without one the merged note goes straight to the folder.
    public init(folder: NoteFolder, remote: any NoteRemote, state: SyncState, writeDraft: DraftWriter? = nil) {
        self.folder = folder
        self.remote = remote
        self.state = state
        self.writeDraft = writeDraft ?? { _, mergedNote in try folder.writeNote(mergedNote) }
    }

    // MARK: Operations

    public func connect(localText: String, importedCommit: String? = nil) async throws -> Outcome {
        try beginExclusiveRun()

        defer { isRunning = false }

        let change = try await retryingOnceIfRemoteMoved {
            try await openRemoteNote(draft: localText, importedCommit: importedCommit)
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

        let change = try await retryingOnceIfRemoteMoved { () -> Change? in
            let incomingChange = try await incomingChange(to: localText)
            let note = incomingChange?.text ?? localText
            let checkpoint = incomingChange?.checkpoint ?? state
            let repositoryAlreadyHasNote = checkpoint.baseCommit != nil && note == checkpoint.baseText

            if repositoryAlreadyHasNote {
                return incomingChange
            }

            return try await upload(
                note, replacing: checkpoint.baseBlob, after: incomingChange?.versionsToRecord ?? []
            )
        }

        guard let change else {
            return outcomeWithoutExchange(of: localText)
        }

        return try await persist(change, draftAtStart: localText)
    }

    // MARK: Steps

    private func incomingChange(to draft: String) async throws -> Change? {
        switch try await remote.head(ifNoneMatch: state.etag) {
        case .unchanged:
            return nil

        case .empty:
            let branchHasDisappeared = state.baseCommit != nil

            if branchHasDisappeared {
                throw SyncError.missingBranch
            }

            return nil

        case .at(let headCommit, let etag) where headCommit == state.baseCommit:
            try rememberEtag(etag)

            return nil

        case .at(let headCommit, let etag):
            let noteAtHead = try await remote.file(at: headCommit)
            let mergedNote = LineMerge.merge(base: state.baseText, ours: draft, theirs: noteAtHead?.text ?? "")
            let newVersions = try await download(after: state.baseCommit)
            let checkpoint = checkpoint(at: headCommit, file: noteAtHead, etag: etag)

            return Change(text: mergedNote, checkpoint: checkpoint, versionsToRecord: newVersions)
        }
    }

    /// The etag lets the next check of an unchanged repository cost nothing.
    private func rememberEtag(_ etag: String?) throws {
        guard etag != state.etag else { return }

        var stateWithEtag = state
        stateWithEtag.etag = etag

        try folder.writeState(stateWithEtag)
        state = stateWithEtag
    }

    private func openRemoteNote(draft: String, importedCommit: String?) async throws -> Change {
        guard case .at(let headCommit, let etag) = try await remote.head(ifNoneMatch: nil) else {
            return try await upload(draft, replacing: nil, after: [])
        }

        let noteAtHead = try await remote.file(at: headCommit)
        let remoteVersions = try await download(after: nil)

        let note = try await noteToStartWith(
            draft: draft, noteAtHead: noteAtHead, headCommit: headCommit, importedCommit: importedCommit
        )

        if let noteAtHead, noteAtHead.text == note {
            let checkpoint = checkpoint(at: headCommit, file: noteAtHead, etag: etag)

            return Change(text: note, checkpoint: checkpoint, versionsToRecord: remoteVersions)
        }

        return try await upload(note, replacing: noteAtHead?.blob, after: remoteVersions)
    }

    private func noteToStartWith(
        draft: String, noteAtHead: RemoteFile?, headCommit: String, importedCommit: String?
    ) async throws -> String {
        let headIsHistoryThisDeviceJustSent = importedCommit == headCommit

        if headIsHistoryThisDeviceJustSent {
            return draft
        }

        if let importedCommit {
            let noteThisDeviceSent = try await remote.file(at: importedCommit)

            return LineMerge.merge(base: noteThisDeviceSent?.text ?? "", ours: draft, theirs: noteAtHead?.text ?? "")
        }

        let noteInRepositoryReplacesDraft = noteAtHead?.text ?? draft

        return noteInRepositoryReplacesDraft
    }

    private func upload(
        _ text: String, replacing blob: String?, after downloadedVersions: [Version]
    ) async throws -> Change {
        let pushed = try await remote.put(text, replacing: blob, date: .now)
        let pushedFile = RemoteFile(text: text, blob: pushed.blob)
        let pushedVersion = Version(id: pushed.commit, date: pushed.date, text: text)

        return Change(
            text: text,
            checkpoint: checkpoint(at: pushed.commit, file: pushedFile, etag: nil),
            versionsToRecord: downloadedVersions + [pushedVersion]
        )
    }

    private func checkpoint(at commit: String, file: RemoteFile?, etag: String?) -> SyncState {
        var checkpoint = state
        checkpoint.baseCommit = commit
        checkpoint.baseBlob = file?.blob
        checkpoint.baseText = file?.text ?? ""
        checkpoint.etag = etag
        checkpoint.lastSynced = .now

        return checkpoint
    }

    private func persist(
        _ change: Change, draftAtStart: String, replacing previousState: SyncState? = nil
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

    private func download(after commit: String?) async throws -> [Version] {
        let knownIDs = Set(try folder.readHistory().map(\.id))
        let unknownCommits = try await remote.commits(after: commit).filter { !knownIDs.contains($0.sha) }
        let remote = self.remote

        let downloadVersion: @Sendable (RemoteCommit) async throws -> Version? = { commit in
            let note = try await remote.file(at: commit.sha)

            return note.map { Version(id: commit.sha, date: commit.date, text: $0.text) }
        }

        var versions: [Version] = []

        try await withThrowingTaskGroup(of: Version?.self) { downloads in
            var remainingCommits = unknownCommits.makeIterator()

            for _ in 0..<Self.maximumConcurrentDownloads {
                guard let commit = remainingCommits.next() else { break }

                downloads.addTask { try await downloadVersion(commit) }
            }

            while let version = try await downloads.next() {
                if let version {
                    versions.append(version)
                }

                if let commit = remainingCommits.next() {
                    downloads.addTask { try await downloadVersion(commit) }
                }
            }
        }

        return versions.sorted { $0.date < $1.date }
    }
}

private enum SyncError: LocalizedError {
    case alreadyRunning
    case missingBranch

    var errorDescription: String? {
        switch self {
        case .alreadyRunning: "Another sync is in progress."
        case .missingBranch: "The connected branch could not be found."
        }
    }
}
