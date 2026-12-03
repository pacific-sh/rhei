import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let intervalKey = "syncIntervalHours"
    static let defaultInterval = 3

    private weak var model: AppModel?
    private var scheduledSave: Task<Void, Never>?
    private var scheduledPull: Task<Void, Never>?
    private var escapeMonitor: Any?
    private var quitting = false

    func attach(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model

        let hours = UserDefaults.standard.integer(forKey: Self.intervalKey)
        scheduleSaves(every: hours)
        scheduledPull = repeating(every: .seconds(10 * 60)) { [weak model] in
            if NSApp.isActive { await model?.pull() }
        }

        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak model] event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard event.keyCode == 53, modifiers.isEmpty else { return event }
            let handled = MainActor.assumeIsolated { model?.escape() == true }
            return handled ? nil : event
        }
    }

    func scheduleSaves(every hours: Int) {
        scheduledSave?.cancel()
        let interval = hours > 0 ? hours : Self.defaultInterval
        scheduledSave = repeating(every: .seconds(Double(interval) * 3600)) { [weak model] in
            _ = await model?.saveNow().result
        }
    }

    private func repeating(every interval: Duration, _ action: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        Task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: interval)
                } catch {
                    return
                }
                await action()
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await model?.pull() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run straight from `swift run`, without an app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        Appearance.apply(UserDefaults.standard.string(forKey: Appearance.key) ?? Appearance.system)
        #if DEBUG
        Debug.applyAppearance()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduledSave?.cancel()
        scheduledPull?.cancel()
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.isLoaded else { return .terminateNow }
        guard !quitting else { return .terminateLater }
        guard model.persistDraft() else { return .terminateCancel }

        quitting = true
        var replied = false
        func reply() {
            guard !replied else { return }
            replied = true
            quitting = false
            sender.reply(toApplicationShouldTerminate: model.persistDraft())
        }

        let save = model.saveNow()
        let deadline = Task {
            try await Task.sleep(for: .seconds(10))
            reply()
        }
        Task {
            _ = await save.result
            deadline.cancel()
            reply()
        }
        return .terminateLater
    }
}
