import AppKit
import Carbon.HIToolbox

/// What only AppKit can tell the app: it launched, it came to the front, a
/// key went down, it is about to quit.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var isQuitting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run straight from `swift run`, without an app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        Appearance.chosen.apply()
        #if DEBUG
        Debug.applyAppearance()
        #endif

        // Esc closes search, then returns to now, wherever the focus is.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [model] event in
            let isEscape = Int(event.keyCode) == kVK_Escape
                && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
            return isEscape && model.escape() ? nil : event
        }

        Task {
            await model.start()
            #if DEBUG
            Debug.applyIfRequested(to: model)
            #endif
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // Coming back to Rhei: look for what other devices pushed.
        Task { await model.pull() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isLoaded else { return .terminateNow }
        guard !isQuitting else { return .terminateLater }
        // The note goes to its file first; quitting only waits for the push.
        guard model.persistDraft() else { return .terminateCancel }

        isQuitting = true
        let push = model.saveNow()
        // Ten seconds, or less when the push finishes first.
        let deadline = Task { try? await Task.sleep(for: .seconds(10)) }
        Task {
            _ = await push.result
            deadline.cancel()
        }
        Task {
            _ = await deadline.value
            isQuitting = false
            // Once more, for what was typed or merged in the meantime.
            sender.reply(toApplicationShouldTerminate: model.persistDraft())
        }
        return .terminateLater
    }
}
