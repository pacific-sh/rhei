import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let longestWaitForPushBeforeQuit: Duration = .seconds(10)

    let model = AppModel()

    private var isWaitingForPushBeforeQuit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        showInDockEvenWithoutAppBundle()
        Appearance.chosen.apply()
        closeSearchOrReturnToNowOnEscape()

        Task {
            await model.start()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task {
            await model.pullRemoteChanges()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isLoaded else { return .terminateNow }
        guard !isWaitingForPushBeforeQuit else { return .terminateLater }
        guard model.persistDraft() else { return .terminateCancel }

        isWaitingForPushBeforeQuit = true

        let push = model.saveNow()
        let deadline = Task { try? await Task.sleep(for: Self.longestWaitForPushBeforeQuit) }

        Task {
            _ = await push.result

            deadline.cancel()
        }

        Task {
            _ = await deadline.value

            isWaitingForPushBeforeQuit = false

            let hasSavedWhatWasTypedMeanwhile = model.persistDraft()

            sender.reply(toApplicationShouldTerminate: hasSavedWhatWasTypedMeanwhile)
        }

        return .terminateLater
    }

    /// `swift run` starts the app without a bundle, as a background process.
    private func showInDockEvenWithoutAppBundle() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    private func closeSearchOrReturnToNowOnEscape() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [model] keyDown in
            let isEscape = Int(keyDown.keyCode) == kVK_Escape
            let hasNoModifiers = keyDown.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
            let wasHandled = isEscape && hasNoModifiers && model.handleEscape()

            return wasHandled ? nil : keyDown
        }
    }
}
