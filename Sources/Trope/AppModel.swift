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

    private let store = NoteStore(repository: GitRepository(root: AppModel.folder()))
    private var saveTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var isSyncing = false
    private var needsSync = false
    private var lastSync = Date.distantPast
    private var started = false
    /// Nothing is written until the note has been read: saving before that
    /// would overwrite it with an empty one.
    private(set) var isLoaded = false
    /// The repository the note syncs to, or nil while it stays on this Mac.
    private(set) var remote: String?

    /// How long after the last keystroke a version is committed and synced.
    private let idleBeforeCommit: Duration = .seconds(30)

    var viewingDay: Int? {
        viewing.map(history.day(ofVersion:))
    }

    // MARK: - Loading and saving

    func start() async {
        guard !started else { return }
        started = true
        do {
            let (text, history, remote) = try await store.run { repository in
                try repository.prepare()
                return (try repository.read(), History(versions: try repository.versions()), repository.remoteURL)
            }
            self.text = text
            self.history = history
            self.remote = remote
            isLoaded = true
            editorCommand = EditorCommand(.end)
            observeApp()
            await sync()
        } catch {
            status = .failed(error.localizedDescription)
        }
        Debug.applyIfRequested(to: self)
    }

    /// From the editor, on every change.
    func edited(_ newText: String) {
        guard isLoaded, newText != text else { return }
        text = newText

        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let snapshot = text
            do {
                try await store.run { try $0.write(snapshot) }
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
        scheduleSync(after: idleBeforeCommit)
    }

    func saveNow() {
        Task { await sync() }
    }

    private func scheduleSync(after delay: Duration) {
        syncTask?.cancel()
        syncTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await sync()
        }
    }

    private struct Outcome: Sendable {
        var text: String
        var history: History
        var error: String?
    }

    /// Commits the note as a version, merges what other devices saved, and
    /// pushes. Typing never waits on it: edits made meanwhile are merged in.
    func sync() async {
        guard isLoaded else { return }
        guard !isSyncing else {
            needsSync = true
            return
        }
        isSyncing = true
        syncTask?.cancel()
        let snapshot = text

        do {
            let outcome = try await store.run { repository -> Outcome in
                try repository.write(snapshot)
                try repository.commit()
                var syncError: String?
                do { try repository.sync() } catch { syncError = error.localizedDescription }
                return Outcome(text: try repository.read(), history: History(versions: try repository.versions()), error: syncError)
            }

            history = outcome.history
            if let viewing, viewing >= history.versions.count { self.viewing = nil }

            if outcome.text != snapshot {
                if text == snapshot {
                    text = outcome.text
                } else {
                    // Typed while syncing: keep both the typing and what arrived.
                    let ours = text
                    text = try await store.run { _ in
                        try GitRepository.merge(base: snapshot, ours: ours, theirs: outcome.text)
                    }
                    needsSync = true
                }
            }
            lastSync = .now
            status = outcome.error.map(Status.failed) ?? .ok
        } catch {
            status = .failed(error.localizedDescription)
        }

        isSyncing = false
        if needsSync {
            needsSync = false
            scheduleSync(after: .seconds(1))
        }
    }

    private func observeApp() {
        let center = NotificationCenter.default
        _ = center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Date.now.timeIntervalSince(self.lastSync) > 60 else { return }
                Task { await self.sync() }
            }
        }
        _ = center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.sync() }
            }
        }
        _ = center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let text = self.text
                self.store.runNow { repository in
                    try? repository.write(text)
                    _ = try? repository.commit()
                }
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

    /// Asks for a repository and syncs the note to it from now on. With gh
    /// signed in, a name is enough and a missing repository is created
    /// private; otherwise it takes any git address.
    func connectGitHub() {
        let github = GitHub.find()
        let login = github?.login()
        let alert = NSAlert()
        alert.messageText = "Sync with GitHub"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 22))
        if let login {
            alert.informativeText = "Notes go to a private repository under \(login). It is created if it doesn't exist."
            field.stringValue = "\(login)/notes"
        } else {
            alert.informativeText = "Paste the address of an empty repository, such as git@github.com:you/notes.git."
            field.placeholderString = "git@github.com:you/notes.git"
        }
        alert.accessoryView = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let input = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }

        let text = self.text
        Task {
            do {
                let url = try await store.run { repository -> String in
                    let isAddress = input.contains(":") || input.hasPrefix("/")
                    let url: String
                    if !isAddress, let github, login != nil {
                        url = try github.privateRepository(input)
                    } else {
                        url = input
                    }
                    try repository.write(text)
                    try repository.commit()
                    try repository.connect(to: url)
                    return url
                }
                remote = url
                await sync()
                let done = NSAlert()
                done.messageText = "Synced with \(GitHub.displayName(of: url))"
                done.informativeText = "The note and its whole history are there now, and every save goes there too."
                done.runModal()
            } catch {
                let failed = NSAlert(error: error)
                failed.messageText = "Couldn't connect to GitHub"
                failed.informativeText = error.localizedDescription
                failed.runModal()
            }
        }
    }

    func openOnGitHub() {
        guard let remote, let url = GitHub.webURL(of: remote) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Folder

    private static func folder() -> URL {
        if let path = ProcessInfo.processInfo.environment["TROPE_DIR"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Trope")
    }
}
