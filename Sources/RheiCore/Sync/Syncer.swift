import Foundation

/// Where this device stands with the repository: the last version both
/// sides agreed on, which every merge starts from.
public struct SyncState: Codable, Sendable, Equatable {
    /// "owner/name".
    public var repository: String
    public var branch: String
    /// The commit, file and text last pulled or pushed; nil before the first.
    public var baseCommit: String?
    public var baseBlob: String?
    public var baseText = ""
    /// Lets an unchanged repository answer "not modified" for free.
    public var etag: String?
    /// When this device last sent or received a version.
    public var lastSynced: Date?
    /// Who commits from this device.
    public var authorName: String
    public var authorEmail: String

    public init(
        repository: String, branch: String, authorName: String = "Rhei", authorEmail: String = "rhei@localhost"
    ) {
        self.repository = repository
        self.branch = branch
        self.authorName = authorName
        self.authorEmail = authorEmail
    }

    /// Both are about the same branch of the same repository.
    public func hasSameRemote(as other: SyncState) -> Bool {
        repository == other.repository && branch == other.branch
    }
}

/// Sends the note to the repository and takes in what other devices sent.
///
/// A sync checkpoint is published only after the network operation succeeds,
/// the versions are on disk, and the editor has saved the merged draft. A
/// failed operation leaves the last agreed text for the next merge to start from.
public actor Syncer {
    /// Saves the merged note where the editor keeps it. `original` is the
    /// draft the sync started from, so that typing since then can be kept.
    public typealias DraftWriter = @Sendable (_ original: String, _ merged: String) async throws -> Void

    public struct Outcome: Sendable {
        /// The note after taking in what the repository had.
        public let text: String
        public let state: SyncState
        /// Every version, when some were sent or received; nil when nothing was.
        public let history: History?
    }

    /// Where a sync arrives, before any of it is written down.
    private struct Change {
        let text: String
        /// The checkpoint that goes with `text`.
        let state: SyncState
        /// To add to the history: what was downloaded, then what was pushed.
        let versions: [Version]
    }

    public private(set) var state: SyncState
    private let folder: NoteFolder
    private let remote: any NoteRemote
    private let writeDraft: DraftWriter
    private var isRunning = false

    /// Without `writeDraft` the merged note goes straight to the folder. A
    /// live editor passes one, to keep what was typed while the sync ran.
    public init(folder: NoteFolder, remote: any NoteRemote, state: SyncState, writeDraft: DraftWriter? = nil) {
        self.folder = folder
        self.remote = remote
        self.state = state
        self.writeDraft = writeDraft ?? { _, merged in try folder.writeNote(merged) }
    }

    // MARK: Operations

    /// Starts syncing with the repository. A note already there replaces
    /// `localText`, unless `importedCommit` says this device's own history
    /// was just sent there: then both are merged.
    public func connect(localText: String, importedCommit: String? = nil) async throws -> Outcome {
        try begin()
        defer { isRunning = false }

        let change = try await retryingIfRemoteMoved {
            try await openRemoteNote(draft: localText, importedCommit: importedCommit)
        }
        return try await persist(change, originalDraft: localText, replacing: try folder.readState())
    }

    /// Takes in what other devices pushed. Never commits.
    public func pull(localText: String) async throws -> Outcome {
        try begin()
        defer { isRunning = false }

        guard let incoming = try await incomingChange(to: localText) else { return unchanged(localText) }
        return try await persist(incoming, originalDraft: localText)
    }

    /// Takes in what other devices pushed, then commits the note if it changed.
    public func push(localText: String) async throws -> Outcome {
        try begin()
        defer { isRunning = false }

        let change = try await retryingIfRemoteMoved { () -> Change? in
            let incoming = try await incomingChange(to: localText)
            let text = incoming?.text ?? localText
            let base = incoming?.state ?? state
            // The repository already has this note: nothing to send.
            if base.baseCommit != nil, text == base.baseText { return incoming }
            return try await upload(text, replacing: base.baseBlob, after: incoming?.versions ?? [])
        }
        guard let change else { return unchanged(localText) }
        return try await persist(change, originalDraft: localText)
    }

    // MARK: Steps

    /// What other devices pushed since the last checkpoint, merged into the
    /// draft; nil when there is nothing new.
    private func incomingChange(to draft: String) async throws -> Change? {
        switch try await remote.head(ifNoneMatch: state.etag) {
        case .unchanged:
            return nil
        case .empty:
            if state.baseCommit != nil { throw SyncError.missingBranch }
            return nil
        case .at(let commit, let etag) where commit == state.baseCommit:
            // Nothing new. Keep the tag that lets the next check cost nothing.
            if etag != state.etag {
                var tagged = state
                tagged.etag = etag
                try folder.writeState(tagged)
                state = tagged
            }
            return nil
        case .at(let commit, let etag):
            let file = try await remote.file(at: commit)
            let merged = LineMerge.merge(base: state.baseText, ours: draft, theirs: file?.text ?? "")
            let versions = try await download(after: state.baseCommit)
            return Change(text: merged, state: checkpoint(at: commit, file: file, etag: etag), versions: versions)
        }
    }

    /// The repository's note as syncing with it starts, with the draft taken in.
    private func openRemoteNote(draft: String, importedCommit: String?) async throws -> Change {
        guard case .at(let head, let etag) = try await remote.head(ifNoneMatch: nil) else {
            // No branch yet: this device's note starts it.
            return try await upload(draft, replacing: nil, after: [])
        }
        let file = try await remote.file(at: head)
        let versions = try await download(after: nil)

        let text: String
        if importedCommit == head {
            // The head is the history this device just sent: nothing to take in.
            text = draft
        } else if let importedCommit {
            // Another device pushed after this one sent its history there.
            let imported = try await remote.file(at: importedCommit)
            text = LineMerge.merge(base: imported?.text ?? "", ours: draft, theirs: file?.text ?? "")
        } else {
            // A note already in the repository replaces this device's.
            text = file?.text ?? draft
        }

        if let file, file.text == text {
            return Change(text: text, state: checkpoint(at: head, file: file, etag: etag), versions: versions)
        }
        return try await upload(text, replacing: file?.blob, after: versions)
    }

    private func upload(_ text: String, replacing blob: String?, after downloaded: [Version]) async throws -> Change {
        let pushed = try await remote.put(text, replacing: blob, date: .now)
        let file = RemoteFile(text: text, blob: pushed.blob)
        let version = Version(id: pushed.commit, date: pushed.date, text: text)
        return Change(
            text: text, state: checkpoint(at: pushed.commit, file: file, etag: nil), versions: downloaded + [version]
        )
    }

    /// Where sync stands once both sides agree on `file` at `commit`.
    private func checkpoint(at commit: String, file: RemoteFile?, etag: String?) -> SyncState {
        var checkpoint = state
        checkpoint.baseCommit = commit
        checkpoint.baseBlob = file?.blob
        checkpoint.baseText = file?.text ?? ""
        checkpoint.etag = etag
        checkpoint.lastSynced = .now
        return checkpoint
    }

    /// Writes a change down in the order that survives a crash: the versions,
    /// the draft, and only then the checkpoint that says both sides agree.
    private func persist(
        _ change: Change, originalDraft: String, replacing previous: SyncState? = nil
    ) async throws -> Outcome {
        let history = History(versions: try folder.appendHistory(change.versions))
        if let previous, !previous.hasSameRemote(as: change.state) {
            // A crash mid-switch must never pair a new draft with the old repository.
            try folder.removeState()
        }
        try await writeDraft(originalDraft, change.text)
        try folder.writeState(change.state)
        state = change.state
        return Outcome(text: change.text, state: state, history: history)
    }

    private func unchanged(_ text: String) -> Outcome {
        Outcome(text: text, state: state, history: nil)
    }

    private func begin() throws {
        guard !isRunning else { throw SyncError.alreadyRunning }
        isRunning = true
    }

    /// Another device can push between reading the repository and writing to
    /// it. Then once more, from the last durable base and the original draft.
    private func retryingIfRemoteMoved<T: Sendable>(_ attempt: () async throws -> T) async throws -> T {
        do {
            return try await attempt()
        } catch is RemoteMoved {
            try Task.checkCancellation()
            return try await attempt()
        }
    }

    /// The note at every commit after `commit`, eight requests at a time.
    private func download(after commit: String?) async throws -> [Version] {
        let known = Set(try folder.readHistory().map(\.id))
        let commits = try await remote.commits(after: commit).filter { !known.contains($0.sha) }
        let remote = self.remote
        let fetch: @Sendable (RemoteCommit) async throws -> Version? = { commit in
            try await remote.file(at: commit.sha).map { Version(id: commit.sha, date: commit.date, text: $0.text) }
        }
        var versions: [Version] = []
        try await withThrowingTaskGroup(of: Version?.self) { group in
            var next = commits.makeIterator()
            for _ in 0..<8 {
                guard let commit = next.next() else { break }
                group.addTask { try await fetch(commit) }
            }
            while let version = try await group.next() {
                if let version { versions.append(version) }
                if let commit = next.next() { group.addTask { try await fetch(commit) } }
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
