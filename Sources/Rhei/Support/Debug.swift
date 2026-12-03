#if DEBUG
import AppKit

/// For checking the UI without clicking: puts the app in a state and saves
/// a picture of the window.
///
///     RHEI_DIR=/tmp/rhei RHEI_STATE="back:3;search:flat" RHEI_SNAPSHOT=/tmp/shot.png RHEI_SNAPSHOT_EXIT=1 swift run Rhei
///
/// States, separated by `;`: `back:N` (N days before the last), `search:QUERY`,
/// `open:QUERY` (open the first older line matching), `type:TEXT` (append to
/// the note), `settings`, `connected` (Settings as if signed in) and
/// `quitafter:SECONDS`. The picture is taken after `RHEI_SNAPSHOT_DELAY`
/// seconds, 1.5 by default.
@MainActor
enum Debug {
    private nonisolated static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// `RHEI_DIR`: a throwaway notes folder instead of `~/Rhei`. Runs on one
    /// never touch the keychain.
    nonisolated static var folder: URL? {
        environment["RHEI_DIR"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    }

    /// `RHEI_APPEARANCE=dark` or `light`: overrides the appearance chosen in Settings.
    static func applyAppearance() {
        environment["RHEI_APPEARANCE"].flatMap(Appearance.init(rawValue:))?.apply()
    }

    static func applyIfRequested(to model: AppModel) {
        for state in (environment["RHEI_STATE"] ?? "").split(separator: ";") {
            apply(String(state), to: model)
        }
        guard let path = environment["RHEI_SNAPSHOT"] else { return }
        let delay = Double(environment["RHEI_SNAPSHOT_DELAY"] ?? "") ?? 1.5
        let exits = environment["RHEI_SNAPSHOT_EXIT"] == "1"
        Task {
            try? await Task.sleep(for: .seconds(delay))
            snapshot(to: URL(fileURLWithPath: path))
            if exits { exit(0) }
        }
    }

    private static func apply(_ state: String, to model: AppModel) {
        let parts = state.split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        switch parts.first {
        case "back":
            let days = model.history.days
            let index = max(0, days.count - 1 - (Int(argument) ?? 1))
            if days.indices.contains(index) { model.show(days[index].last) }
        case "search":
            model.openSearch()
            model.setQuery(argument)
        case "open":
            model.setQuery(argument)
            if let hit = model.hits.first(where: { !$0.isCurrent }) { model.open(hit) }
        case "type":
            model.edited(model.text + argument.replacingOccurrences(of: "\\n", with: "\n"))
        case "settings":
            // Only a view or the menu can open Settings: press ⌘, in the app menu.
            if let menu = NSApp.mainMenu?.items.first?.submenu,
               let item = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) {
                menu.performActionForItem(at: item)
            }
        case "connected":
            model.debugPretendConnected()
        case "quitafter":
            // From a run loop timer, like a real ⌘Q, not from inside a task.
            Timer.scheduledTimer(withTimeInterval: Double(argument) ?? 1, repeats: false) { _ in
                MainActor.assumeIsolated { NSApp.terminate(nil) }
            }
        default:
            break
        }
    }

    private static func snapshot(to url: URL) {
        guard let window = NSApp.orderedWindows.first(where: \.isVisible) ?? NSApp.windows.first(where: \.isVisible),
              let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
