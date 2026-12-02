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

/// Keeps one device's note in step with the repository.
///
/// - `connect` on first use: an empty repository gets this note; otherwise
///   the repository's note (and history) replaces this device's.
/// - `pull` brings in what other devices pushed and merges it line by line
///   with local edits. It creates no commits.
/// - `push` pulls first, then commits the note if it changed.
public actor Syncer {
    public struct Outcome: Sendable {
        /// The note after merging; write it to the editor.
        public var text: String
        /// Versions new to this device, oldest first.
        public var added: [Version]
        /// On a first connection, the repository's whole history.
        public var replacedHistory: [Version]?
    }

    public private(set) var state: SyncState
    private let folder: NoteFolder
    private let remote: NoteRemote

    public init(folder: NoteFolder, remote: NoteRemote, state: SyncState) {
        self.folder = folder
        self.remote = remote
        self.state = state
    }

    public func connect(localText: String) async throws -> Outcome {
        switch try await remote.head(ifNoneMatch: nil) {
        case .empty, .unchanged:
            let pushed = try await remote.put(localText, replacing: nil, date: .now)
            try settle(commit: pushed.commit, blob: pushed.blob, text: localText, etag: nil)
            let version = Version(id: pushed.commit, date: pushed.date, text: localText)
            try folder.appendHistory([version])
            return Outcome(text: localText, added: [version])

        case .at(let commit, let etag):
            let file = try await remote.file(at: commit)
            // Already here (the Mac sent its history with git): carry on.
            if try folder.readHistory().contains(where: { $0.id == commit }) {
                try settle(commit: commit, blob: file?.blob, text: file?.text ?? "", etag: etag)
                return Outcome(text: localText, added: [])
            }
            // The repository's history joins this device's, so switching
            // repositories never loses what was here.
            let history = try folder.appendHistory(try await download(after: nil))
            try settle(commit: commit, blob: file?.blob, text: file?.text ?? "", etag: etag)
            return Outcome(text: file?.text ?? "", added: [], replacedHistory: history)
        }
    }

    /// Nil when nothing new arrived.
    public func pull(localText: String) async throws -> Outcome? {
        guard case .at(let commit, let etag) = try await remote.head(ifNoneMatch: state.etag) else { return nil }
        guard commit != state.baseCommit else {
            state.etag = etag
            try folder.writeState(state)
            return nil
        }
        let file = try await remote.file(at: commit)
        let theirs = file?.text ?? ""
        let merged = LineMerge.merge(base: state.baseText, ours: localText, theirs: theirs)
        let added = try await download(after: state.baseCommit)
        try folder.appendHistory(added)
        try settle(commit: commit, blob: file?.blob, text: theirs, etag: etag)
        return Outcome(text: merged, added: added)
    }

    public func push(localText: String) async throws -> Outcome {
        var outcome = try await pull(localText: localText) ?? Outcome(text: localText, added: [])
        guard outcome.text != state.baseText || state.baseCommit == nil else { return outcome }
        do {
            let pushed = try await remote.put(outcome.text, replacing: state.baseBlob, date: .now)
            try settle(commit: pushed.commit, blob: pushed.blob, text: outcome.text, etag: nil)
            let version = Version(id: pushed.commit, date: pushed.date, text: outcome.text)
            try folder.appendHistory([version])
            outcome.added.append(version)
            return outcome
        } catch is RemoteMoved {
            // Pushed from elsewhere between our pull and our push: once more.
            let retry = try await push(localText: outcome.text)
            return Outcome(text: retry.text, added: outcome.added + retry.added)
        }
    }

    /// Only a real exchange (connecting, receiving or sending a version)
    /// moves `lastSynced`; a check that finds nothing new does not.
    private func settle(commit: String, blob: String?, text: String, etag: String?) throws {
        state.lastSynced = .now
        state.baseCommit = commit
        state.baseBlob = blob
        state.baseText = text
        state.etag = etag
        try folder.writeState(state)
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
