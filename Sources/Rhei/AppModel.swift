import AppKit
import Observation
import RheiCore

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
    private(set) var isSyncing = false
    private var needsPush = false
    private var started = false
    /// Nothing is written until the note has been read: saving before that
    /// would overwrite it with an empty one.
    private(set) var isLoaded = false
    /// "owner/name" of the repository the note syncs with, or nil.
    private(set) var remote: String?
    /// The GitHub login, while signed in.
    private(set) var account: String?
    /// The signed-in user's repositories, for picking one in Settings.
    private(set) var repositories: [GitHubAPI.Repository] = []
    private(set) var lastSynced: Date?
    /// The note as last agreed with the repository; nil when not connected.
    private(set) var baseText: String?

    var hasUnsentChanges: Bool {
        baseText.map { $0 != text } ?? false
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
            try folder.prepare()
            try await importGitHistoryIfNeeded()
            text = try folder.readNote()
            versions = try folder.readHistory()
            history = History(versions: versions)
            let token = Self.token()
            if token != nil {
                account = UserDefaults.standard.string(forKey: Self.loginKey)
            }
            if let state = folder.readState(), let token {
                syncer = Syncer(folder: folder, remote: GitHubNote(api: GitHubAPI(token: token), state: state), state: state)
                remote = state.repository
                lastSynced = state.lastSynced
                baseText = state.baseText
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
                await refreshSyncState(syncer)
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
            await refreshSyncState(syncer)
            status = .ok
        } catch {
            status = .failed(error.localizedDescription)
        }
        isSyncing = false
    }

    private func refreshSyncState(_ syncer: Syncer) async {
        let state = await syncer.state
        lastSynced = state.lastSynced
        baseText = state.baseText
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

    private static let loginKey = "githubLogin"

    /// Signs in with a code typed on github.com. The repository is picked
    /// afterwards, in Settings.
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
                let user = try await GitHubAPI(token: token).user()
                try TokenStore.save(token)
                account = user.login
                UserDefaults.standard.set(user.login, forKey: Self.loginKey)
                NSApp.activate()
                await loadRepositories()
            } catch {
                report("Couldn't log in to GitHub", error)
            }
        }
    }

    func loadRepositories() async {
        guard account != nil, let token = Self.token() else { return }
        do {
            repositories = try await GitHubAPI(token: token).repositories()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Syncs with `repository` from now on. Switching from another one asks
    /// first, and sends this note to the old one before leaving it.
    func choose(_ repository: GitHubAPI.Repository) {
        guard repository.fullName != remote, let token = Self.token() else { return }
        if let remote {
            let alert = NSAlert()
            alert.messageText = "Sync with \(repository.fullName) instead?"
            alert.informativeText = "If it already has a note, that note replaces this one here. The history of \(remote) stays in the timeline."
            alert.addButton(withTitle: "Switch")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        Task {
            if syncer != nil { await push() }
            await connect(token: token, repository: repository)
        }
    }

    /// Creates a private repository and syncs with it.
    func createRepository() {
        guard let token = Self.token() else { return }
        let alert = NSAlert()
        alert.messageText = "New private repository"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        field.stringValue = "notes"
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        Task {
            do {
                let repository = try await GitHubAPI(token: token).createPrivateRepository(name)
                repositories.insert(repository, at: 0)
                if syncer != nil { await push() }
                await connect(token: token, repository: repository)
            } catch {
                report("Couldn't create the repository", error)
            }
        }
    }

    /// An empty repository gets this note (and, from a Mac that kept its
    /// notes in git, that history as it is); otherwise the repository's note
    /// replaces this one and the two histories are joined.
    private func connect(token: String, repository: GitHubAPI.Repository) async {
        do {
            let api = GitHubAPI(token: token)
            let user = try await api.user()
            let state = SyncState(
                repository: repository.fullName, branch: repository.defaultBranch,
                authorName: user.name ?? user.login, authorEmail: user.email
            )
            let note = GitHubNote(api: api, state: state)
            let root = folder.root
            if try await note.head(ifNoneMatch: nil) == .empty,
               FileManager.default.fileExists(atPath: root.appending(path: ".git").path) {
                try await Task.detached {
                    try GitRepository(root: root).pushHistory(toGitHub: repository.fullName, branch: repository.defaultBranch, token: token)
                }.value
            }
            let syncer = Syncer(folder: folder, remote: note, state: state)
            isSyncing = true
            let snapshot = text
            let outcome = try await syncer.connect(localText: snapshot)
            isSyncing = false
            apply(outcome, snapshot: snapshot)
            self.syncer = syncer
            remote = repository.fullName
            await refreshSyncState(syncer)
            status = .ok
            await push()
        } catch {
            isSyncing = false
            report("Couldn't connect to \(repository.fullName)", error)
        }
    }

    func logOut() {
        TokenStore.delete()
        UserDefaults.standard.removeObject(forKey: Self.loginKey)
        try? folder.writeState(nil)
        syncer = nil
        remote = nil
        account = nil
        repositories = []
        lastSynced = nil
        baseText = nil
        status = .ok
    }

    func openOnGitHub() {
        guard let remote, let url = URL(string: "https://github.com/\(remote)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func report(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    /// For a picture of Settings while connected, without signing in.
    func debugPretendConnected() {
        account = "esafev"
        repositories = ["esafev/notes", "esafev/obsidian-vault", "esafev/dotfiles"].map {
            try! JSONDecoder().decode(GitHubAPI.Repository.self, from: Data(#"{"full_name":"\#($0)","default_branch":"main","private":true}"#.utf8))
        }
        remote = "esafev/notes"
        lastSynced = Date.now.addingTimeInterval(-120)
        baseText = text + "x"
    }

    // MARK: - Folder

    /// The GitHub token. Runs on a test folder (RHEI_DIR) stay signed out and
    /// never touch the keychain.
    private static func token() -> String? {
        ProcessInfo.processInfo.environment["RHEI_DIR"] == nil ? TokenStore.load() : nil
    }

    private static func folderURL() -> URL {
        if let path = ProcessInfo.processInfo.environment["RHEI_DIR"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folder = home.appending(path: "Rhei")
        // The app was first called Trope: its folder moves over once.
        let earlier = home.appending(path: "Trope")
        let files = FileManager.default
        if !files.fileExists(atPath: folder.path), files.fileExists(atPath: earlier.path) {
            try? files.moveItem(at: earlier, to: folder)
        }
        return folder
    }
}
