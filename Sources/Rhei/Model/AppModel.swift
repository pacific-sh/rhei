import AppKit
import Observation
import RheiCore

@MainActor @Observable
final class AppModel {
    enum Status: Equatable {
        case ok
        case failed(String)
    }

    /// The note now. The editor writes here on every keystroke.
    private(set) var text = ""
    private(set) var history = History.empty
    /// Nothing is written until the note has been read: saving before that
    /// would overwrite it with an empty one.
    private(set) var isLoaded = false
    private(set) var status = Status.ok
    /// The version on screen, or nil for now (editable).
    private var viewedID: Version.ID?
    var viewing: Int? {
        guard let viewedID else { return nil }
        return history.versions.firstIndex { $0.id == viewedID }
    }
    private(set) var isSearchOpen = false
    private(set) var query = ""
    private(set) var hits: [History.Hit] = []
    private(set) var editorCommand: EditorCommand?
    private(set) var pastCommand: EditorCommand?

    let github = GitHubAccount()
    private var checkpoint: SyncState?
    var remote: String? { checkpoint?.repository }
    var lastSynced: Date? { checkpoint?.lastSynced }
    var hasUnsentChanges: Bool { checkpoint.map { $0.baseText != text } ?? false }

    private let operations = SyncQueue()
    var isSyncing: Bool { operations.isBusy }
    private(set) var isChangingRepository = false

    #if DEBUG
    /// Lets a debug state open Settings, which only a view can do.
    var debugOpenSettings = false
    #endif

    private let folder: NoteFolder
    private var started = false
    private var saveTask: Task<Void, Never>?
    /// Present while signed in to GitHub and connected to a repository.
    private var syncer: Syncer?
    private var intervalTask: Task<Void, Never>?
    private var pullTask: Task<Void, Never>?

    init(folder: NoteFolder = NoteFolder(root: AppModel.folderURL())) {
        self.folder = folder
    }

    /// Versions are saved and pushed at launch, on quit, on ⌘S, and every
    /// this many hours while Rhei is open (Settings). Typing only writes the
    /// file, so nothing is lost in between.
    static let intervalKey = "syncIntervalHours"
    static let defaultInterval = 3
    /// While Rhei is in front, how often it looks for changes from other
    /// devices. Looking costs nothing when there are none, and pulling never
    /// commits.
    private static let pullEvery: Duration = .seconds(10 * 60)

    var viewingDay: Int? {
        viewing.map(history.day(ofVersion:))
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
            observeApp()
            restartInterval()
            startPulling()
            try await saveNow().value
        } catch {
            status = .failed(error.localizedDescription)
        }
        #if DEBUG
        Debug.applyIfRequested(to: self)
        #endif
    }

    func loadNote() async throws {
        let folder = self.folder
        history = try await Task.detached {
            try folder.prepare()
            if !folder.hasHistory, Self.isGitFolder(folder) {
                try folder.writeHistory(GitRepository(root: folder.root).versions())
            }
            return History(versions: try folder.readHistory())
        }.value
        text = try folder.readNote()
        editorCommand = EditorCommand(.end)
        isLoaded = true
    }

    private func observeApp() {
        let center = NotificationCenter.default
        // Coming back to Rhei: look for what other devices pushed.
        _ = center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.pull() }
            }
        }
        // Esc closes search, then returns to now.
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let isEscape = event.keyCode == 53 && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
            let handled = isEscape && MainActor.assumeIsolated { self?.escape() ?? false }
            return handled ? nil : event
        }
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
        perform(save: true) { try await self.save() }
    }

    private func perform(save: Bool = false, _ work: @escaping @MainActor () async throws -> Void) -> Task<Void, any Error> {
        operations.submit(save: save) {
            do {
                try await work()
                self.status = .ok
            } catch {
                self.status = .failed(error.localizedDescription)
                throw error
            }
        }
    }

    private func save() async throws {
        guard isLoaded else { return }
        let snapshot = text
        try folder.writeNote(snapshot)
        saveTask?.cancel()
        if let syncer {
            apply(try await syncer.push(localText: snapshot))
        } else if history.versions.last?.text != snapshot {
            let folder = self.folder
            let version = Version(id: "local-\(UUID().uuidString)", date: .now, text: snapshot)
            let saved = try await Task.detached {
                History(versions: try folder.appendHistory([version]))
            }.value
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
            status = .failed(error.localizedDescription)
            return false
        }
    }

    /// Pushes every few hours while open; restarted when the interval changes.
    func restartInterval() {
        intervalTask?.cancel()
        let stored = UserDefaults.standard.integer(forKey: Self.intervalKey)
        let hours = stored > 0 ? stored : Self.defaultInterval
        intervalTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(hours * 3600))
                guard !Task.isCancelled else { return }
                _ = await saveNow().result
            }
        }
    }

    private func startPulling() {
        pullTask?.cancel()
        pullTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pullEvery)
                guard !Task.isCancelled else { return }
                if NSApp.isActive { await pull() }
            }
        }
    }

    func pull() async {
        guard isLoaded, !isSyncing, let syncer else { return }
        _ = await perform {
            if let result = try await syncer.pull(localText: self.text) { self.apply(result) }
        }.result
    }

    func restoreConnection(_ remote: any NoteRemote, state: SyncState) {
        syncer = makeSyncer(remote: remote, state: state)
        checkpoint = state
    }

    private func makeSyncer(remote: any NoteRemote, state: SyncState) -> Syncer {
        Syncer(folder: folder, remote: remote, state: state) { @MainActor [weak self] original, merged in
            guard let self else { throw CancellationError() }
            if let checkpoint, checkpoint.repository != state.repository || checkpoint.branch != state.branch {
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
        if viewing == nil { viewedID = nil }
        if isSearchOpen { setQuery(query) }
    }

    // MARK: - Time

    func show(version: Int?) {
        let id = version.map { history.versions[$0].id }
        guard id != viewedID else { return }
        viewedID = id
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
            if viewing == nil { editorCommand = EditorCommand(.focus) }
            return true
        }
        if viewing != nil {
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
        if hit.isCurrent {
            show(version: nil)
            if let range = text.range(of: hit.text) {
                editorCommand = EditorCommand(.select(NSRange(range, in: text)))
            }
        } else if let first = hit.first {
            show(version: first)
            let past = history.versions[first].text
            if let range = past.range(of: hit.text) {
                pastCommand = EditorCommand(.select(NSRange(range, in: past)))
            }
        }
    }

    // MARK: - GitHub

    func choose(_ repository: GitHubAPI.Repository) async throws {
        guard repository.fullName != remote else { return }
        try await changeRepository { try await self.github.destination(for: repository, importing: self.legacyRepository) }
    }

    func createRepository(_ name: String) async throws {
        try await changeRepository {
            let repository = try await self.github.createRepository(name)
            return try await self.github.destination(for: repository, importing: self.legacyRepository)
        }
    }

    private var legacyRepository: GitRepository? {
        guard syncer == nil, Self.isGitFolder(folder) else { return nil }
        return GitRepository(root: folder.root)
    }

    func changeRepository(_ destination: @escaping @MainActor () async throws -> RepositoryDestination) async throws {
        try await perform {
            guard self.isLoaded else { throw CancellationError() }
            self.isChangingRepository = true
            defer { self.isChangingRepository = false }

            // The outgoing draft must be safe before any incoming note replaces it.
            try await self.save()
            let target = try await destination()
            let next = self.makeSyncer(remote: target.remote, state: target.state)
            let outcome = try await next.connect(localText: self.text, importedCommit: target.importedCommit)
            self.syncer = next
            self.apply(outcome)
        }.value
    }

    func logOut() async throws {
        try await perform {
            try self.folder.writeState(nil)
            self.syncer = nil
            self.checkpoint = nil
            self.github.signOut()
        }.value
    }

    nonisolated private static func isGitFolder(_ folder: NoteFolder) -> Bool {
        FileManager.default.fileExists(atPath: folder.root.appending(path: ".git").path)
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
