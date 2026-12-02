import AppKit
import SwiftUI

@main
struct RheiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Rhei", id: "main") {
            ContentView(model: model)
                .background(WindowStyle())
                .task {
                    appDelegate.model = model
                    await model.start()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .saveItem) {
                Button("Save") { model.saveNow() }
                    .keyboardShortcut("s")
            }
            CommandGroup(replacing: .textEditing) {
                Button("Search") { model.openSearch() }
                    .keyboardShortcut("f")
            }
        }

        Settings {
            SettingsView(model: model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Settings chosen when the app was called Trope come along once,
        // before the window opens, so it opens where it was.
        if let earlier = UserDefaults(suiteName: "app.trope.mac") {
            for key in [Appearance.key, AppModel.intervalKey, "NSWindow Frame main"] where UserDefaults.standard.object(forKey: key) == nil {
                if let value = earlier.object(forKey: key) { UserDefaults.standard.set(value, forKey: key) }
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run straight from `swift run`, without an app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        Appearance.apply(UserDefaults.standard.string(forKey: Appearance.key) ?? Appearance.system)
        Debug.applyAppearance()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// Sends the last version before quitting.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        Task {
            await model.syncBeforeQuit()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// View → Appearance: follow the system, or keep Rhei light or dark.
@MainActor
enum Appearance {
    static let key = "appearance"
    static let system = "system"
    static let light = "light"
    static let dark = "dark"

    static func apply(_ value: String) {
        switch value {
        case dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case light: NSApp.appearance = NSAppearance(named: .aqua)
        default: NSApp.appearance = nil
        }
    }
}
