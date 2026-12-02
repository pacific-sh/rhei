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

    private var quitting = false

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

/// Follow the system, or keep Rhei light or dark.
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
