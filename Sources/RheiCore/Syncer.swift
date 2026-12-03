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
    public var baseText: String
    /// Lets an unchanged repository answer "not modified" for free.
    public var etag: String?
    /// When this device last sent or received a version.
    public var lastSynced: Date?
    /// Who commits from this device.
    public var authorName: String
    public var authorEmail: String

    public init(repository: String, branch: String, authorName: String = "Rhei", authorEmail: String = "rhei@localhost") {
        self.repository = repository
        self.branch = branch
        self.authorName = authorName
        self.authorEmail = authorEmail
        baseText = ""
    }

    public func sharesBranch(with other: SyncState) -> Bool {
        repository == other.repository && branch == other.branch
    }
}

/// Synchronizes one note with one repository. A failed operation leaves the
/// last agreed text available for the next three-way merge.
public actor Syncer {
    public struct Outcome: Sendable {
        public let text: String
        public let state: SyncState
        public let added: [Version]
        public fileprivate(set) var history: History?
        public var replacedHistory: [Version]? { history?.versions }
    }

    public private(set) var state: SyncState
    private let folder: NoteFolder
    private let remote: any NoteRemote
    private let writeDraft: @Sendable (_ original: String, _ merged: String) async throws -> Void
    private var running = false

    public init(
        folder: NoteFolder,
        remote: any NoteRemote,
        state: SyncState,
        writeDraft: (@Sendable (String, String) async throws -> Void)? = nil
    ) {
        self.folder = folder
        self.remote = remote
        self.state = state
        self.writeDraft = writeDraft ?? { _, merged in try folder.writeNote(merged) }
    }

    public func pull(localText: String) async throws -> Outcome? {
        try beginSync()
        defer { running = false }

        guard let incoming = try await incomingChanges(to: localText) else { return nil }
        return try await persist(incoming, originalDraft: localText)
    }

    public func push(localText: String) async throws -> Outcome {
        try beginSync()
        defer { running = false }

        let change = try await retryIfRemoteMoved {
            let incoming = try await incomingChanges(to: localText)
            let draft = incoming?.text ?? localText
            let base = incoming?.state ?? state

            if base.baseCommit != nil && draft == base.baseText { return incoming }
            return try await upload(draft, replacing: base.baseBlob, after: incoming?.added ?? [])
        }

        guard let change else { return Outcome(text: localText, state: state, added: []) }
        return try await persist(change, originalDraft: localText)
    }

    public func connect(localText: String, importedCommit: String? = nil) async throws -> Outcome {
        try beginSync()
        defer { running = false }

        let destination = try await retryIfRemoteMoved {
            try await openRemoteNote(withDraft: localText, importedCommit: importedCommit)
        }
        let previous = try folder.loadState()
        return try await persist(destination, originalDraft: localText, previousConnection: previous)
    }

    private func incomingChanges(to draft: String) async throws -> Outcome? {
        switch try await remote.head(ifNoneMatch: state.etag) {
        case .unchanged:
            return nil
        case .empty:
            guard state.baseCommit == nil else { throw SyncError.missingBranch }
            return nil
        case .at(let commit, let etag) where commit == state.baseCommit:
            if etag != state.etag {
                var cached = state
                cached.etag = etag
                try folder.writeState(cached)
                state = cached
            }
            return nil
        case .at(let commit, let etag):
            let file = try await remote.file(at: commit)
            let merged = LineMerge.merge(base: state.baseText, ours: draft, theirs: file?.text ?? "")
            let versions = try await download(after: state.baseCommit)
            return outcome(draft: merged, commit: commit, file: file, etag: etag, versions: versions)
        }
    }

    private func openRemoteNote(withDraft draft: String, importedCommit: String?) async throws -> Outcome {
        guard case let .at(head, etag) = try await remote.head(ifNoneMatch: nil) else {
            return try await upload(draft, replacing: nil, after: [])
        }

        let file = try await remote.file(at: head)
        let versions = try await download(after: nil)
        let text: String
        if importedCommit == head {
            text = draft
        } else if let importedCommit {
            // Another device pushed between the Git import and this read.
            let imported = try await remote.file(at: importedCommit)
            text = LineMerge.merge(base: imported?.text ?? "", ours: draft, theirs: file?.text ?? "")
        } else {
            text = file?.text ?? draft
        }

        if let file, file.text == text {
            return outcome(draft: text, commit: head, file: file, etag: etag, versions: versions)
        }
        return try await upload(text, replacing: file?.blob, after: versions)
    }

    private func upload(_ text: String, replacing blob: String?, after downloaded: [Version]) async throws -> Outcome {
        let saved = try await remote.put(text, replacing: blob, date: .now)
        let file = RemoteFile(text: text, blob: saved.blob)
        let version = Version(id: saved.commit, date: saved.date, text: text)
        return outcome(draft: text, commit: saved.commit, file: file, etag: nil, versions: downloaded + [version])
    }

    private func outcome(draft: String, commit: String, file: RemoteFile?, etag: String?, versions: [Version]) -> Outcome {
        var checkpoint = state
        checkpoint.baseCommit = commit
        checkpoint.baseText = file?.text ?? ""
        checkpoint.baseBlob = file?.blob
        checkpoint.etag = etag
        checkpoint.lastSynced = .now
        return Outcome(text: draft, state: checkpoint, added: versions)
    }

    private func persist(_ change: Outcome, originalDraft: String, previousConnection: SyncState? = nil) async throws -> Outcome {
        var saved = change
        saved.history = History(versions: try folder.appendHistory(change.added))
        if let previousConnection, !previousConnection.sharesBranch(with: change.state) {
            // Recover from a quit mid-switch with a local draft instead of pairing it with the old repository.
            try folder.writeState(nil)
        }
        // The editor includes any typing since the network request began.
        try await writeDraft(originalDraft, change.text)
        try folder.writeState(change.state)
        state = change.state
        return saved
    }

    private func beginSync() throws {
        guard !running else { throw SyncError.alreadyRunning }
        running = true
    }

    private func retryIfRemoteMoved<Result: Sendable>(_ operation: () async throws -> Result) async throws -> Result {
        do {
            return try await operation()
        } catch is RemoteMoved {
            try Task.checkCancellation()
            return try await operation()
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
