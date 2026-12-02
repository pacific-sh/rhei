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
                .task {
                    appDelegate.model = model
                    await model.start()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                if let remote = model.remote {
                    Button("Open \(remote) on GitHub") { model.openOnGitHub() }
                    Button("Log Out of GitHub") { model.logOut() }
                } else {
                    Button("Log In with GitHub…") { model.logIn() }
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

        Settings {
            SyncSettings(model: model)
        }
    }
}

/// ⌘, : how often Trope saves a version and syncs while open.
private struct SyncSettings: View {
    let model: AppModel
    @AppStorage(AppModel.intervalKey) private var hours = AppModel.defaultInterval

    var body: some View {
        Form {
            Picker("Sync every", selection: $hours) {
                ForEach([1, 3, 6, 12, 24], id: \.self) { Text($0 == 1 ? "hour" : "\($0) hours").tag($0) }
            }
            Text("Also at launch, on quit and on ⌘S. Changes from other devices come in whenever Trope is in front.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 320)
        .onChange(of: hours) { model.restartInterval() }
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
