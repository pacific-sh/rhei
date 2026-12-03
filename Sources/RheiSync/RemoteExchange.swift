import Foundation
import RheiNote

/// One attempt at talking to the repository: what it has for this device,
/// and what this device sends it. Nothing here writes to the folder.
struct RemoteExchange {
    enum Incoming {
        case nothing
        /// The etag lets the next check of an unchanged repository cost nothing.
        case nothingNew(etag: String?)
        case change(SyncChange)
    }

    private static let maximumConcurrentDownloads = 8

    let remote: any NoteRemote
    let state: SyncState
    let folder: NoteFolder

    func incoming(mergedInto draft: String) async throws -> Incoming {
        switch try await remote.head(ifNoneMatch: state.etag) {
        case .unchanged:
            return .nothing

        case .empty:
            let branchHasDisappeared = state.baseCommit != nil

            if branchHasDisappeared {
                throw SyncError.missingBranch
            }

            return .nothing

        case .at(let headCommit, let etag) where headCommit == state.baseCommit:
            return .nothingNew(etag: etag)

        case .at(let headCommit, let etag):
            let noteAtHead = try await remote.file(at: headCommit)
            let mergedNote = LineMerge.merge(base: state.baseText, ours: draft, theirs: noteAtHead?.text ?? "")
            let newVersions = try await download(after: state.baseCommit)
            let checkpoint = state.agreeing(on: noteAtHead, at: headCommit, etag: etag)

            return .change(SyncChange(text: mergedNote, checkpoint: checkpoint, versionsToRecord: newVersions))
        }
    }

    func opening(draft: String, importedCommit: String?) async throws -> SyncChange {
        guard case .at(let headCommit, let etag) = try await remote.head(ifNoneMatch: nil) else {
            return try await upload(draft, replacing: nil, after: [])
        }

        let noteAtHead = try await remote.file(at: headCommit)
        let remoteVersions = try await download(after: nil)

        let note = try await noteToStartWith(
            draft: draft, noteAtHead: noteAtHead, headCommit: headCommit, importedCommit: importedCommit
        )

        if let noteAtHead, noteAtHead.text == note {
            let checkpoint = state.agreeing(on: noteAtHead, at: headCommit, etag: etag)

            return SyncChange(text: note, checkpoint: checkpoint, versionsToRecord: remoteVersions)
        }

        return try await upload(note, replacing: noteAtHead?.blob, after: remoteVersions)
    }

    func upload(
        _ text: String, replacing blob: String?, after downloadedVersions: [Version]
    ) async throws -> SyncChange {
        let pushed = try await remote.put(text, replacing: blob, date: .now)
        let pushedFile = RemoteFile(text: text, blob: pushed.blob)
        let pushedVersion = Version(id: pushed.commit, date: pushed.date, text: text)

        return SyncChange(
            text: text,
            checkpoint: state.agreeing(on: pushedFile, at: pushed.commit, etag: nil),
            versionsToRecord: downloadedVersions + [pushedVersion]
        )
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
