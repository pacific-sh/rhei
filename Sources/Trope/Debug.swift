import AppKit

/// Puts the app in a given state and saves a picture of the window, so
/// changes can be checked without clicking around:
///
///     TROPE_STATE="back:3;search:flat" TROPE_SNAPSHOT=/tmp/shot.png TROPE_SNAPSHOT_EXIT=1 swift run
///
/// States, separated by `;`: `back:N` (N days back), `search:QUERY` (open
/// search), `open:QUERY` (open the first gone line matching), `hover:N`
/// (show the rail label N days back), `type:TEXT` (append to the note).
@MainActor
enum Debug {
    static func applyIfRequested(to model: AppModel) {
        let environment = ProcessInfo.processInfo.environment
        if let states = environment["TROPE_STATE"] {
            for state in states.split(separator: ";") {
                apply(String(state), to: model)
            }
        }
        if let path = environment["TROPE_SNAPSHOT"] {
            let delay = Double(environment["TROPE_SNAPSHOT_DELAY"] ?? "") ?? 1.5
            Task {
                try? await Task.sleep(for: .seconds(delay))
                snapshot(to: URL(fileURLWithPath: path))
                if environment["TROPE_SNAPSHOT_EXIT"] == "1" { exit(0) }
            }
        }
    }

    private static func apply(_ state: String, to model: AppModel) {
        let parts = state.split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        switch parts.first {
        case "back":
            for _ in 0..<(Int(argument) ?? 1) { model.step(-1) }
        case "search":
            model.openSearch()
            model.setQuery(argument)
        case "open":
            model.setQuery(argument)
            if let hit = model.hits.first(where: { !$0.isCurrent }) { model.open(hit) }
        case "hover":
            let back = Int(argument) ?? 0
            model.debugHover = back == 0 ? .some(nil) : .some(max(0, model.history.days.count - back))
        case "type":
            model.edited(model.text + argument.replacingOccurrences(of: "\\n", with: "\n"))
        default:
            break
        }
    }

    private static func snapshot(to url: URL) {
        guard let window = NSApp.windows.first(where: \.isVisible),
              let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
