import AppKit
import SwiftUI
import TropeCore

@main
struct TropeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some Scene {
        Window("Trope", id: "main") {
            ContentView(model: model)
                .background(WindowStyle())
                .task { await model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                if let remote = model.remote {
                    Button("Open \(GitHub.displayName(of: remote)) on GitHub") { model.openOnGitHub() }
                } else {
                    Button("Sync with GitHub…") { model.connectGitHub() }
                }
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { model.saveNow() }
                    .keyboardShortcut("s")
            }
            CommandGroup(replacing: .textEditing) {
                Button("Search") { model.openSearch() }
                    .keyboardShortcut("f")
            }
            CommandGroup(before: .toolbar) {
                Picker("Appearance", selection: $appearance) {
                    Text("System").tag(Appearance.system)
                    Text("Light").tag(Appearance.light)
                    Text("Dark").tag(Appearance.dark)
                }
                .onChange(of: appearance) { Appearance.apply(appearance) }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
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
}

/// View → Appearance: follow the system, or keep Trope light or dark.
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
