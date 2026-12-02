import AppKit
import Observation
import TropeCore

/// Something an editor should do once: put the cursor somewhere, or take focus.
struct EditorCommand: Equatable {
    enum Action: Equatable {
        case end
        case select(NSRange)
        case focus
    }

    let id = UUID()
    let action: Action

    init(_ action: Action) {
        self.action = action
    }
}

@MainActor @Observable
final class AppModel {
    enum Status: Equatable {
        case ok
        case failed(String)
    }

    /// The note now. The editor writes here on every keystroke.
    private(set) var text = ""
    private(set) var history = History.empty
    /// The version on screen, or nil for now (editable).
    private(set) var viewing: Int?
    var isSearchOpen = false
    private(set) var query = ""
    private(set) var hits: [History.Hit] = []
    private(set) var status = Status.ok
    private(set) var editorCommand: EditorCommand?
    private(set) var pastCommand: EditorCommand?
    /// Lets a debug state open Settings, which only a view can do.
    var debugOpenSettings = false

    private let folder = NoteFolder(root: AppModel.folderURL())
    /// Present while signed in to GitHub and connected to a repository.
    private var syncer: Syncer?
    private var versions: [Version] = []
    private var saveTask: Task<Void, Never>?
    private var intervalTask: Task<Void, Never>?
    private var pullTask: Task<Void, Never>?
    private var isSyncing = false
    private var needsPush = false
    private var started = false
    /// Nothing is written until the note has been read: saving before that
    /// would overwrite it with an empty one.
    private(set) var isLoaded = false
    /// "owner/name" of the repository the note syncs with, or nil.
    private(set) var remote: String?

    /// Versions are saved and pushed at launch, on quit, on ⌘S, and every
    /// this many hours while Trope is open (Settings). Typing only writes the
    /// file, so nothing is lost in between.
    static let intervalKey = "syncIntervalHours"
    static let defaultInterval = 3
    /// While Trope is in front, how often it looks for changes from other
    /// devices. Looking costs nothing when there are none, and pulling never
    /// commits.
    private static let pullEvery: Duration = .seconds(60)

    var viewingDay: Int? {
        viewing.map(history.day(ofVersion:))
    }

    // MARK: - Loading and saving

    func start() async {
        guard !started else { return }
        started = true
        do {
            try folder.prepare()
            try await importGitHistoryIfNeeded()
            text = try folder.readNote()
            versions = try folder.readHistory()
            history = History(versions: versions)
            if let state = folder.readState(), let token = TokenStore.load() {
                syncer = Syncer(folder: folder, remote: GitHubNote(api: GitHubAPI(token: token), state: state), state: state)
                remote = state.repository
            }
            isLoaded = true
            editorCommand = EditorCommand(.end)
            observeApp()
            restartInterval()
            startPulling()
            await push()
        } catch {
            status = .failed(error.localizedDescription)
        }
        Debug.applyIfRequested(to: self)
    }

    /// The first time this version runs on a folder that was a git
    /// repository, its commits become the history.
    private func importGitHistoryIfNeeded() async throws {
        let root = folder.root
        guard !folder.hasHistory, FileManager.default.fileExists(atPath: root.appending(path: ".git").path) else { return }
        let versions = try await Task.detached { try GitRepository(root: root).versions() }.value
        try folder.writeHistory(versions)
    }

    /// From the editor, on every change.
    func edited(_ newText: String) {
        guard isLoaded, newText != text else { return }
        text = newText

        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            do {
                try folder.writeNote(text)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    func saveNow() {
        Task { await push() }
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
                await push()
            }
        }
    }

    private func startPulling() {
        pullTask?.cancel()
        pullTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pullEvery)
                if NSApp.isActive { await pull() }
            }
        }
    }

    /// On quit: save the last version and send it. Gives up after a while,
    /// so a dead network never holds the app open; the file is saved anyway.
    func syncBeforeQuit() async {
        guard isLoaded else { return }
        try? folder.writeNote(text)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.push() }
            group.addTask { try? await Task.sleep(for: .seconds(10)) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Saves the note as a version: on GitHub when connected (merging what
    /// other devices pushed first), otherwise only here.
    func push() async {
        guard isLoaded else { return }
        guard !isSyncing else {
            needsPush = true
            return
        }
        isSyncing = true
        let snapshot = text
        try? folder.writeNote(snapshot)
        if let syncer {
            do {
                apply(try await syncer.push(localText: snapshot), snapshot: snapshot)
                status = .ok
            } catch {
                status = .failed(error.localizedDescription)
            }
        } else {
            keepLocalVersion(snapshot)
        }
        isSyncing = false
        if needsPush {
            needsPush = false
            Task { await push() }
        }
    }

    /// Brings in what other devices pushed. Never commits.
    func pull() async {
        guard isLoaded, let syncer, !isSyncing else { return }
        isSyncing = true
        let snapshot = text
        do {
            if let outcome = try await syncer.pull(localText: snapshot) {
                apply(outcome, snapshot: snapshot)
            }
            status = .ok
        } catch {
            status = .failed(error.localizedDescription)
        }
        isSyncing = false
    }

    /// Takes in what a sync brought: new versions, and the merged note. If
    /// typing happened while it ran, the typing is merged in too.
    private func apply(_ outcome: Syncer.Outcome, snapshot: String) {
        if let replaced = outcome.replacedHistory {
            versions = replaced
        } else if !outcome.added.isEmpty {
            let known = Set(versions.map(\.id))
            versions += outcome.added.filter { !known.contains($0.id) }
            versions.sort { $0.date < $1.date }
        }
        if outcome.replacedHistory != nil || !outcome.added.isEmpty {
            history = History(versions: versions)
            if let viewing, viewing >= history.versions.count { self.viewing = nil }
            if isSearchOpen { setQuery(query) }
        }
        if outcome.text != snapshot {
            text = text == snapshot ? outcome.text : LineMerge.merge(base: snapshot, ours: text, theirs: outcome.text)
            try? folder.writeNote(text)
        }
    }

    private func keepLocalVersion(_ text: String) {
        guard versions.last?.text != text else { return }
        let version = Version(id: "local-\(UUID().uuidString)", date: .now, text: text)
        versions.append(version)
        _ = try? folder.appendHistory([version])
        history = History(versions: versions)
    }

    private func observeApp() {
        let center = NotificationCenter.default
        _ = center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isLoaded { try? self.folder.writeNote(self.text) }
            }
        }
        // Coming back to Trope: look for what other devices pushed.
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

    // MARK: - Time

    func show(version: Int?) {
        guard version != viewing else { return }
        viewing = version
        if version == nil { editorCommand = EditorCommand(.focus) }
    }

    func show(day: Int?) {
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

    /// Opens search with an empty field.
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

    /// Signs in with a code typed on github.com, picks (or creates) a private
    /// repository, and connects: an empty repository gets this note and its
    /// history; otherwise the repository's note replaces this one.
    func logIn() {
        Task {
            do {
                let code = try await DeviceLogin.start()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code.userCode, forType: .string)
                let ask = NSAlert()
                ask.messageText = "Log in with GitHub"
                ask.informativeText = "Enter this code on GitHub (it's copied):\n\n\(code.userCode)"
                ask.addButton(withTitle: "Open GitHub")
                ask.addButton(withTitle: "Cancel")
                guard ask.runModal() == .alertFirstButtonReturn else { return }
                NSWorkspace.shared.open(code.verificationURL)

                let token = try await DeviceLogin.token(for: code)
                let api = GitHubAPI(token: token)
                let user = try await api.user()
                NSApp.activate()
                guard let name = askRepository(suggesting: "\(user.login)/notes") else { return }
                let repository: GitHubAPI.Repository
                if let existing = try await api.repository(name) {
                    repository = existing
                } else {
                    repository = try await api.createPrivateRepository(String(name.split(separator: "/").last ?? Substring(name)))
                }
                try TokenStore.save(token)
                try await connect(api: api, token: token, repository: repository, user: user)

                let done = NSAlert()
                done.messageText = "Synced with \(repository.fullName)"
                done.informativeText = "Trope sends the note at launch, on quit, on ⌘S and every few hours, and brings in changes from your other devices."
                done.runModal()
            } catch {
                let failed = NSAlert()
                failed.messageText = "Couldn't connect to GitHub"
                failed.informativeText = error.localizedDescription
                failed.runModal()
            }
        }
    }

    private func connect(api: GitHubAPI, token: String, repository: GitHubAPI.Repository, user: GitHubAPI.User) async throws {
        let state = SyncState(
            repository: repository.fullName, branch: repository.defaultBranch,
            authorName: user.name ?? user.login, authorEmail: user.email
        )
        let note = GitHubNote(api: api, state: state)
        // A Mac that kept its notes in git sends that history as it is, in one go.
        let root = folder.root
        if try await note.head(ifNoneMatch: nil) == .empty,
           FileManager.default.fileExists(atPath: root.appending(path: ".git").path) {
            try await Task.detached {
                try GitRepository(root: root).pushHistory(toGitHub: repository.fullName, branch: repository.defaultBranch, token: token)
            }.value
        }
        let syncer = Syncer(folder: folder, remote: note, state: state)
        let snapshot = text
        apply(try await syncer.connect(localText: snapshot), snapshot: snapshot)
        self.syncer = syncer
        remote = repository.fullName
        await push()
    }

    private func askRepository(suggesting name: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Which repository?"
        alert.informativeText = "A private repository is created if it doesn't exist."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 22))
        field.stringValue = name
        alert.accessoryView = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    func logOut() {
        TokenStore.delete()
        try? folder.writeState(nil)
        syncer = nil
        remote = nil
        status = .ok
    }

    func openOnGitHub() {
        guard let remote, let url = URL(string: "https://github.com/\(remote)") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Folder

    private static func folderURL() -> URL {
        if let path = ProcessInfo.processInfo.environment["TROPE_DIR"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Trope")
    }
}
