import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let longestWaitForPushBeforeQuit: Duration = .seconds(10)

    let note: Note
    let store: NoteStore
    let navigation: Navigation

    private var isWaitingForPushBeforeQuit = false

    override init() {
        let note = Note()

        self.note = note
        store = NoteStore(note: note)
        navigation = Navigation(note: note)

        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        showInDockEvenWithoutAppBundle()
        Appearance.chosen.apply()
        closeSearchOrReturnToNowOnEscape()

        Task {
            await store.start(whenLoaded: navigation.moveToEndOfNote)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task {
            await store.pullRemoteChanges()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard note.isLoaded else { return .terminateNow }
        guard !isWaitingForPushBeforeQuit else { return .terminateLater }
        guard store.persistDraft() else { return .terminateCancel }

        isWaitingForPushBeforeQuit = true

        let push = store.saveNow()
        let deadline = Task { try? await Task.sleep(for: Self.longestWaitForPushBeforeQuit) }

        Task {
            _ = await push.result

            deadline.cancel()
        }

        Task {
            _ = await deadline.value

            isWaitingForPushBeforeQuit = false

            let hasSavedWhatWasTypedMeanwhile = store.persistDraft()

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
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [navigation] keyDown in
            let isEscape = Int(keyDown.keyCode) == kVK_Escape
            let hasNoModifiers = keyDown.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
            let wasHandled = isEscape && hasNoModifiers && navigation.handleEscape()

            return wasHandled ? nil : keyDown
        }
    }
}
