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
}

/// A sync checkpoint is published only after the network operation succeeds,
/// the versions are on disk, and the editor has saved the merged draft.
public actor Syncer {
    public struct Outcome: Sendable {
        public let text: String
        public let state: SyncState
        public let added: [Version]
        public let history: History?
        public var replacedHistory: [Version]? { history?.versions }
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

    private struct Update {
        var text: String
        var state: SyncState
        var versions: [Version] = []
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
    private let writeDraft: @Sendable (_ original: String, _ merged: String) async throws -> Void
    private var running = false

    /// A live editor can incorporate typing since the request started and
    /// write the resulting draft before the sync checkpoint advances.
    public init(folder: NoteFolder, remote: any NoteRemote, state: SyncState,
                writeDraft: (@Sendable (String, String) async throws -> Void)? = nil) {
        self.folder = folder
        self.remote = remote
        self.state = state
        self.writeDraft = writeDraft ?? { _, merged in try folder.writeNote(merged) }
    }

    public func connect(localText: String, importedCommit: String? = nil) async throws -> Outcome {
        try await run(.connect(importedCommit: importedCommit), draft: localText)
    }

    public func pull(localText: String) async throws -> Outcome? {
        let outcome = try await run(.pull, draft: localText)
        return outcome.history == nil ? nil : outcome
    }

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

        let history: History?
        if update.exchanged {
            history = History(versions: try folder.appendHistory(update.versions))
            if operation.isConnection, let previous = try folder.loadState(),
               previous.repository != update.state.repository || previous.branch != update.state.branch {
                // A crash mid-switch must never pair a new draft with the old repository.
                try folder.writeState(nil)
            }
            try await writeDraft(draft, update.text)
        } else {
            history = nil
        }
        if state != update.state {
            try folder.writeState(update.state)
            state = update.state
        }
        return Outcome(text: update.text, state: state, added: update.versions, history: history)
    }

    private func reconcile(_ operation: Operation, draft: String) async throws -> Update {
        var update = Update(text: draft, state: state)
        let connecting = operation.isConnection
        let head = try await remote.head(ifNoneMatch: connecting ? nil : state.etag)
        var createFile = false
        switch head {
        case .unchanged:
            break
        case .empty:
            if state.baseCommit != nil && !connecting { throw SyncError.missingBranch }
            createFile = true
        case .at(let commit, let etag) where !connecting && commit == state.baseCommit:
            update.state.etag = etag
        case .at(let commit, let etag):
            let file = try await remote.file(at: commit)
            let theirs = file?.text ?? ""
            switch operation {
            case .connect(let importedCommit):
                if let importedCommit, importedCommit != commit {
                    let imported = try await remote.file(at: importedCommit)
                    update.text = LineMerge.merge(base: imported?.text ?? "", ours: draft, theirs: theirs)
                } else if importedCommit == nil, let file {
                    update.text = file.text
                }
                createFile = file == nil
            case .pull, .push:
                update.text = LineMerge.merge(base: state.baseText, ours: draft, theirs: theirs)
            }
            update.versions = try await download(after: connecting ? nil : state.baseCommit)
            update.record(commit: commit, blob: file?.blob, text: theirs, etag: etag)
        }

        if operation != .pull && (createFile || update.text != update.state.baseText || update.state.baseCommit == nil) {
            let pushed = try await remote.put(update.text, replacing: update.state.baseBlob, date: .now)
            update.versions.append(Version(id: pushed.commit, date: pushed.date, text: update.text))
            update.record(commit: pushed.commit, blob: pushed.blob, text: update.text, etag: nil)
        }
        return update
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
