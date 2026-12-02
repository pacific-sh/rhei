import AppKit

/// For checking the UI without clicking: puts the app in a state and saves
/// a picture of the window.
///
///     TROPE_STATE="back:3;search:flat" TROPE_SNAPSHOT=/tmp/shot.png TROPE_SNAPSHOT_EXIT=1 swift run Trope
///
/// States, separated by `;`: `back:N` (N days before the last), `search:QUERY`,
/// `open:QUERY` (open the first older line matching), `type:TEXT` (append to the note).
@MainActor
enum Debug {
    /// `TROPE_APPEARANCE=dark` or `light`: overrides the system appearance.
    static func applyAppearance() {
        switch ProcessInfo.processInfo.environment["TROPE_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
    }

    static func applyIfRequested(to model: AppModel) {
        let environment = ProcessInfo.processInfo.environment
        for state in (environment["TROPE_STATE"] ?? "").split(separator: ";") {
            apply(String(state), to: model)
        }
        guard let path = environment["TROPE_SNAPSHOT"] else { return }
        let delay = Double(environment["TROPE_SNAPSHOT_DELAY"] ?? "") ?? 1.5
        Task {
            try? await Task.sleep(for: .seconds(delay))
            snapshot(to: URL(fileURLWithPath: path))
            if environment["TROPE_SNAPSHOT_EXIT"] == "1" { exit(0) }
        }
    }

    private static func apply(_ state: String, to model: AppModel) {
        let parts = state.split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        let days = model.history.days.count
        switch parts.first {
        case "back":
            model.show(day: max(0, days - 1 - (Int(argument) ?? 1)))
        case "search":
            model.openSearch()
            model.setQuery(argument)
        case "open":
            model.setQuery(argument)
            if let hit = model.hits.first(where: { !$0.isCurrent }) { model.open(hit) }
        case "type":
            model.edited(model.text + argument.replacingOccurrences(of: "\\n", with: "\n"))
        default:
            break
        }
    }

    /// Draws every visible window of the app at its place on screen, so
    /// popovers such as search suggestions are in the picture too.
    private static func snapshot(to url: URL) {
        let windows = NSApp.windows.filter(\.isVisible).sorted { $0.orderedIndex > $1.orderedIndex }
        guard let main = windows.last else { return }
        let bounds = windows.reduce(main.frame) { $0.union($1.frame) }
        let scale = main.backingScaleFactor
        guard let canvas = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return }
        canvas.size = bounds.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
        for window in windows {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let origin = NSPoint(x: window.frame.minX - bounds.minX, y: window.frame.minY - bounds.minY)
            bitmap.draw(in: NSRect(origin: origin, size: window.frame.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        NSGraphicsContext.restoreGraphicsState()
        try? canvas.representation(using: .png, properties: [:])?.write(to: url)
    }
}
