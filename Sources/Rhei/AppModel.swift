import Foundation
import Observation
import RheiCore

@MainActor @Observable
final class AppModel {
    private(set) var text = ""
    private(set) var history = History.empty
    private(set) var viewedVersion: Version?
    private(set) var isLoaded = false
    private(set) var errorMessage: String?

    private(set) var isSearchOpen = false
    private(set) var query = ""
    private(set) var hits: [History.Hit] = []
    private(set) var editorCommand: EditorCommand?
    private(set) var pastCommand: EditorCommand?

    let github = GitHubAccount()
    private(set) var isChangingRepository = false
    var isSyncing: Bool { lastOperation != nil }
    var remote: String? { checkpoint?.repository }
    var lastSynced: Date? { checkpoint?.lastSynced }
    var hasUnsentChanges: Bool { checkpoint.map { $0.baseText != text } ?? false }

    private var checkpoint: SyncState?
    private var syncer: Syncer?
    private var lastOperation: Task<Void, any Error>?
    @ObservationIgnored private var lastRequestID = 0
    @ObservationIgnored private var saveIsQueued = false

    #if DEBUG
    /// Lets a debug state open Settings, which only a view can do.
    var debugOpenSettings = false
    #endif

    private let folder: NoteFolder
    private var started = false
    private var saveTask: Task<Void, Never>?

    init(folder: NoteFolder = NoteFolder(root: AppModel.folderURL())) {
        self.folder = folder
    }

    var viewingDay: Int? {
        guard let viewedVersion else { return nil }
        let index = history.versions.firstIndex { $0.id == viewedVersion.id }
        return index.map(history.day(ofVersion:))
    }

    // MARK: - Loading and saving

    func start() async {
        guard !started else { return }
        started = true
        do {
            try await loadNote()
            github.restore()
            if let api = github.api, let state = try folder.loadState() {
                restoreConnection(GitHubNote(api: api, state: state), state: state)
            }
            try await saveNow().value
        } catch {
            errorMessage = error.localizedDescription
        }
        #if DEBUG
        Debug.applyIfRequested(to: self)
        #endif
    }

    func loadNote() async throws {
        let note = try await folder.open()
        text = note.text
        history = note.history
        editorCommand = EditorCommand(.end)
        isLoaded = true
    }

    /// From the editor, on every change.
    func edited(_ newText: String) {
        guard isLoaded, !isChangingRepository, newText != text else { return }
        text = newText

        saveTask?.cancel()
        saveTask = Task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            _ = persistDraft()
        }
    }

    // MARK: - Sync

    @discardableResult
    func saveNow() -> Task<Void, any Error> {
        enqueue(coalescingSaves: true, saveCurrentVersion)
    }

    private func saveCurrentVersion() async throws {
        guard isLoaded else { return }
        let snapshot = text
        try folder.writeNote(snapshot)
        saveTask?.cancel()
        if let syncer {
            let saved = try await syncer.push(localText: snapshot)
            apply(saved)
        } else if history.versions.last?.text != snapshot {
            let saved = try await folder.saveLocalVersion(snapshot)
            updateHistory(saved)
        }
    }

    /// The delegate also calls this at the quit deadline, after any last edits.
    func persistDraft() -> Bool {
        guard isLoaded else { return true }
        do {
            try folder.writeNote(text)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func pull() async {
        guard isLoaded, !isSyncing, let syncer else { return }
        _ = await enqueue {
            if let incoming = try await syncer.pull(localText: self.text) {
                self.apply(incoming)
            }
        }.result
    }

    func restoreConnection(_ remote: any NoteRemote, state: SyncState) {
        syncer = makeSyncer(remote: remote, state: state)
        checkpoint = state
    }

    private func makeSyncer(remote: any NoteRemote, state: SyncState) -> Syncer {
        Syncer(folder: folder, remote: remote, state: state) { @MainActor [weak self] original, merged in
            guard let self else { throw CancellationError() }
            if let checkpoint, !checkpoint.sharesBranch(with: state) {
                // Syncer has disconnected the old checkpoint on disk before
                // writing a draft belonging to another repository.
                self.syncer = nil
                self.checkpoint = nil
            }
            let draft = LineMerge.merge(base: original, ours: text, theirs: merged)
            try folder.writeNote(draft)
            text = draft
        }
    }

    private func apply(_ outcome: Syncer.Outcome) {
        checkpoint = outcome.state
        if let history = outcome.history { updateHistory(history) }
    }

    private func updateHistory(_ saved: History) {
        history = saved
        if let selected = viewedVersion {
            viewedVersion = saved.versions.first { $0.id == selected.id }
        }
        if isSearchOpen { setQuery(query) }
    }

    // MARK: - Timeline

    func show(version index: Int?) {
        let version = index.map { history.versions[$0] }
        guard version?.id != viewedVersion?.id else { return }
        viewedVersion = version
        pastCommand = nil
        if version == nil { editorCommand = EditorCommand(.focus) }
    }

    func show(day: Int?) {
        if let day, !history.days.indices.contains(day) { return }
        show(version: day.map { history.days[$0].last })
    }

    @discardableResult
    func escape() -> Bool {
        if isSearchOpen {
            isSearchOpen = false
            if viewedVersion == nil { editorCommand = EditorCommand(.focus) }
            return true
        }
        if viewedVersion != nil {
            show(version: nil)
            return true
        }
        return false
    }

    // MARK: - Search

    func openSearch() {
        setQuery("")
        isSearchOpen = true
    }

    func setQuery(_ query: String) {
        self.query = query
        hits = history.search(query, current: text)
    }

    /// Lines in the note now are selected in the editor; older ones open the
    /// day they were written.
    func open(_ hit: History.Hit) {
        isSearchOpen = false
        guard hit.isCurrent || hit.first != nil else { return }
        show(version: hit.isCurrent ? nil : hit.first)

        let displayedText = viewedVersion?.text ?? text
        guard let range = displayedText.range(of: hit.text) else { return }
        let selection = EditorCommand(.select(NSRange(range, in: displayedText)))
        if hit.isCurrent {
            editorCommand = selection
        } else {
            pastCommand = selection
        }
    }

    // MARK: - GitHub

    func choose(_ repository: GitHubAPI.Repository) async throws {
        guard repository.fullName != remote else { return }
        try await changeRepository {
            try await self.github.destination(for: repository, importing: self.legacyRepository)
        }
    }

    func createRepository(_ name: String) async throws {
        try await changeRepository {
            let repository = try await self.github.createRepository(name)
            return try await self.github.destination(for: repository, importing: self.legacyRepository)
        }
    }

    private var legacyRepository: GitRepository? {
        syncer == nil ? folder.gitRepository : nil
    }

    func changeRepository(_ destination: @escaping @MainActor () async throws -> RepositoryDestination) async throws {
        try await enqueue {
            guard self.isLoaded else { throw CancellationError() }
            self.isChangingRepository = true
            defer { self.isChangingRepository = false }

            // The outgoing draft must be safe before any incoming note replaces it.
            try await self.saveCurrentVersion()
            let target = try await destination()
            let next = self.makeSyncer(remote: target.remote, state: target.state)
            let outcome = try await next.connect(localText: self.text, importedCommit: target.importedCommit)
            self.syncer = next
            self.apply(outcome)
        }.value
    }

    func logOut() async throws {
        try await enqueue {
            try self.folder.writeState(nil)
            self.syncer = nil
            self.checkpoint = nil
            self.github.signOut()
        }.value
    }

    /// Requests run in arrival order. Repeated saves can share the last
    /// request until it starts reading the draft.
    private func enqueue(
        coalescingSaves: Bool = false,
        _ work: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, any Error> {
        if coalescingSaves, saveIsQueued, let lastOperation { return lastOperation }
        let previous = lastOperation
        lastRequestID += 1
        let requestID = lastRequestID
        saveIsQueued = coalescingSaves

        let task = Task {
            _ = await previous?.result
            if requestID == lastRequestID { saveIsQueued = false }
            defer {
                if requestID == lastRequestID { lastOperation = nil }
            }
            do {
                try await work()
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
                throw error
            }
        }
        lastOperation = task
        return task
    }

    private static func folderURL() -> URL {
        #if DEBUG
        if let path = ProcessInfo.processInfo.environment["RHEI_DIR"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Rhei")
    }

    #if DEBUG
    // MARK: - Debug

    /// For a picture of Settings while connected, without signing in.
    func debugPretendConnected() {
        github.preview()
        var state = SyncState(repository: "esafev/notes", branch: "main")
        state.lastSynced = Date.now.addingTimeInterval(-120)
        state.baseText = text + "x"
        checkpoint = state
    }
    #endif
}
