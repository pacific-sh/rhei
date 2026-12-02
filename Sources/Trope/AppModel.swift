import AppKit
import Observation
import TropeCore

/// Something the editor should do once: put the cursor somewhere, or take focus.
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
        case starting
        /// Saved and versioned in the folder; no remote to sync with.
        case local
        case syncing
        case synced(Date)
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
    /// Days on which a search hit was first written; the rail marks them.
    private(set) var markedDays: Set<Int> = []
    private(set) var status = Status.starting
    private(set) var editorCommand: EditorCommand?
    /// Lets a snapshot show the rail's hover label.
    var debugHover: Int??

    private(set) var store: NoteStore
    private var saveTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var isSyncing = false
    private var needsSync = false
    private var lastSync = Date.distantPast
    private var hasRemote = false
    private var started = false

    /// How long after the last keystroke a version is committed and synced.
    private let idleBeforeCommit: Duration = .seconds(30)

    init() {
        store = NoteStore(repository: GitRepository(root: Self.folder()))
    }

    var viewingDay: Int? {
        viewing.map(history.day(ofVersion:))
    }

    var fileURL: URL { store.repository.fileURL }

    // MARK: - Loading and saving

    func start() async {
        guard !started else { return }
        started = true
        observeApp()
        await load()
        Debug.applyIfRequested(to: self)
    }

    private func load() async {
        do {
            let (text, history) = try await store.run { repository in
                try repository.prepare()
                return (try repository.read(), History(versions: try repository.versions()))
            }
            self.text = text
            self.history = history
            viewing = nil
            editorCommand = EditorCommand(.end)
            refreshSearch()
            await sync()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// From the editor, on every change.
    func edited(_ newText: String) {
        guard newText != text else { return }
        text = newText
        if !query.isEmpty { refreshSearch() }

        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await writeToDisk()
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

    private func writeToDisk() async {
        let snapshot = text
        do {
            try await store.run { try $0.write(snapshot) }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private struct Outcome: Sendable {
        var text: String
        var history: History
        var remote: Remote
        enum Remote: Sendable { case none, synced, failed(String) }
    }

    /// Commits the note as a version, merges what other devices saved, and
    /// pushes. Typing never waits on it: edits made meanwhile are merged in.
    func sync() async {
        guard !isSyncing else {
            needsSync = true
            return
        }
        isSyncing = true
        syncTask?.cancel()
        let snapshot = text
        if hasRemote { status = .syncing }

        do {
            let outcome = try await store.run { repository -> Outcome in
                try repository.write(snapshot)
                try repository.commit()
                var remote = Outcome.Remote.none
                if repository.hasRemote {
                    do {
                        try repository.sync()
                        remote = .synced
                    } catch {
                        remote = .failed(error.localizedDescription)
                    }
                }
                return Outcome(text: try repository.read(), history: History(versions: try repository.versions()), remote: remote)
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
            if case .none = outcome.remote { hasRemote = false } else { hasRemote = true }
            switch outcome.remote {
            case .none: status = .local
            case .synced: status = .synced(.now)
            case .failed(let message): status = .failed(message)
            }
        } catch {
            status = .failed(error.localizedDescription)
        }

        refreshSearch()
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
        // Esc steps back out: search, then the past, then the highlight.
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

    /// Moves a day back (-1) or forward (+1). Forward from the last day is now.
    func step(_ delta: Int) {
        guard !history.days.isEmpty else { return }
        let target: Int?
        if let day = viewingDay {
            let next = day + delta
            target = next >= history.days.count ? nil : max(0, next)
        } else {
            target = delta < 0 ? history.latestDay(differingFrom: text) : nil
        }
        show(day: target)
    }

    /// Puts a line from the past back at the end of the note.
    func bringBack(_ line: String) {
        let trimmed = text.replacing(/\s+$/, with: "")
        edited(trimmed.isEmpty ? line + "\n" : trimmed + "\n\n" + line + "\n")
    }

    /// Esc: closes search, then returns to now, then clears the highlight.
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
        if !query.isEmpty {
            setQuery("")
            return true
        }
        return false
    }

    // MARK: - Search

    func openSearch() {
        isSearchOpen = true
    }

    func setQuery(_ query: String) {
        self.query = query
        refreshSearch()
    }

    private func refreshSearch() {
        hits = history.search(query, current: text)
        markedDays = history.days(of: hits)
    }

    func open(_ hit: History.Hit) {
        isSearchOpen = false
        if hit.isCurrent {
            show(version: nil)
            if let range = text.range(of: hit.text) {
                editorCommand = EditorCommand(.select(NSRange(range, in: text)))
            }
        } else if let first = hit.first {
            show(version: first)
        }
    }

    // MARK: - Folder

    private static let folderKey = "folder"

    private static func folder() -> URL {
        if let path = ProcessInfo.processInfo.environment["TROPE_DIR"] {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        if let path = UserDefaults.standard.string(forKey: folderKey) {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Trope")
    }

    func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.message = "Trope keeps note.txt here, in a git repository. Add a GitHub remote to sync."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await sync()
            UserDefaults.standard.set(url.path, forKey: Self.folderKey)
            store = NoteStore(repository: GitRepository(root: url))
            await load()
        }
    }
}
