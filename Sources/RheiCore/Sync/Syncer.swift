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
/// the versions are on disk, and the editor has saved the merged draft.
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

    private enum Operation: Equatable {
        case connect(importedCommit: String?)
        case pull
        case push

        var isConnection: Bool {
            if case .connect = self { return true }
            return false
        }
    }

    /// What one attempt arrives at, before any of it is written down.
    private struct Update {
        var text: String
        var state: SyncState
        /// To add to the history: what was downloaded, then what was pushed.
        var versions: [Version] = []
        /// A version was sent or received.
        var exchanged = false

        mutating func record(commit: String, blob: String?, text: String, etag: String?) {
            state.lastSynced = .now
            state.baseCommit = commit
            state.baseBlob = blob
            state.baseText = text
            state.etag = etag
            exchanged = true
        }
    }

    public private(set) var state: SyncState
    private let folder: NoteFolder
    private let remote: any NoteRemote
    private let writeDraft: DraftWriter
    private var running = false

    /// Without `writeDraft` the merged note goes straight to the folder. A
    /// live editor passes one, to keep what was typed while the sync ran.
    public init(folder: NoteFolder, remote: any NoteRemote, state: SyncState, writeDraft: DraftWriter? = nil) {
        self.folder = folder
        self.remote = remote
        self.state = state
        self.writeDraft = writeDraft ?? { _, merged in try folder.writeNote(merged) }
    }

    /// Starts syncing with the repository. A note already there replaces
    /// `localText`, unless `importedCommit` says this device's own history
    /// was just sent there: then both are merged.
    public func connect(localText: String, importedCommit: String? = nil) async throws -> Outcome {
        try await run(.connect(importedCommit: importedCommit), draft: localText)
    }

    /// Takes in what other devices pushed. Never commits.
    public func pull(localText: String) async throws -> Outcome {
        try await run(.pull, draft: localText)
    }

    /// Takes in what other devices pushed, then commits the note if it changed.
    public func push(localText: String) async throws -> Outcome {
        try await run(.push, draft: localText)
    }

    private func run(_ operation: Operation, draft: String) async throws -> Outcome {
        guard !running else { throw SyncError.alreadyRunning }
        running = true
        defer { running = false }

        let update: Update
        do {
            update = try await reconcile(operation, draft: draft)
        } catch is RemoteMoved {
            // Retry once from the last durable base and the original draft.
            try Task.checkCancellation()
            update = try await reconcile(operation, draft: draft)
        }

        var history: History?
        if update.exchanged {
            history = History(versions: try folder.appendHistory(update.versions))
            if operation.isConnection, try folder.readState()?.hasSameRemote(as: update.state) == false {
                // A crash mid-switch must never pair a new draft with the old repository.
                try folder.removeState()
            }
            try await writeDraft(draft, update.text)
        }
        if state != update.state {
            try folder.writeState(update.state)
            state = update.state
        }
        return Outcome(text: update.text, state: state, history: history)
    }

    /// One attempt: read the repository's head, merge the draft with it, and
    /// push the result unless only pulling.
    private func reconcile(_ operation: Operation, draft: String) async throws -> Update {
        var update = Update(text: draft, state: state)
        let connecting = operation.isConnection
        // The repository has no note yet, so one is pushed even if it is empty.
        var needsFile = false

        switch try await remote.head(ifNoneMatch: connecting ? nil : state.etag) {
        case .unchanged:
            break
        case .empty:
            if state.baseCommit != nil && !connecting { throw SyncError.missingBranch }
            needsFile = true
        case .at(let commit, let etag) where !connecting && commit == state.baseCommit:
            update.state.etag = etag
        case .at(let commit, let etag):
            let file = try await remote.file(at: commit)
            update.text = try await merge(draft, with: file, at: commit, for: operation)
            update.versions = try await download(after: connecting ? nil : state.baseCommit)
            update.record(commit: commit, blob: file?.blob, text: file?.text ?? "", etag: etag)
            needsFile = connecting && file == nil
        }

        let isUnsent = update.text != update.state.baseText || update.state.baseCommit == nil
        if operation != .pull, needsFile || isUnsent {
            let pushed = try await remote.put(update.text, replacing: update.state.baseBlob, date: .now)
            update.versions.append(Version(id: pushed.commit, date: pushed.date, text: update.text))
            update.record(commit: pushed.commit, blob: pushed.blob, text: update.text, etag: nil)
        }
        return update
    }

    /// The draft after taking in `theirs`, the note at the repository's head.
    private func merge(
        _ draft: String, with theirs: RemoteFile?, at head: String, for operation: Operation
    ) async throws -> String {
        switch operation {
        case .connect(let imported?) where imported != head:
            // Another device pushed after this one sent its history there.
            let base = try await remote.file(at: imported)?.text ?? ""
            return LineMerge.merge(base: base, ours: draft, theirs: theirs?.text ?? "")
        case .connect(.some):
            // The head is the history this device just sent: nothing to take in.
            return draft
        case .connect(nil):
            // A note already in the repository replaces this device's.
            return theirs?.text ?? draft
        case .pull, .push:
            return LineMerge.merge(base: state.baseText, ours: draft, theirs: theirs?.text ?? "")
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
