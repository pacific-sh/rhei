import AppKit
import SwiftUI

@main
struct TropeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Trope", id: "main") {
            ContentView(model: model)
                .task { await model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 720)
        .commands { TropeCommands(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run straight from `swift run`, without an app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct TropeCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Show Note in Finder") { model.revealInFinder() }
            Button("Change Notes Folder…") { model.chooseFolder() }
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save and Sync") { model.saveNow() }
                .keyboardShortcut("s")
        }
        // Replaces Find and Spelling: ⌘F searches the whole history instead.
        CommandGroup(replacing: .textEditing) {
            Button("Search Everything…") { model.openSearch() }
                .keyboardShortcut("f")
        }
        CommandMenu("Time") {
            Button("Back a Day") { model.step(-1) }
                .keyboardShortcut("[")
            Button("Forward a Day") { model.step(1) }
                .keyboardShortcut("]")
            Button("Back to Now") { model.escape() }
        }
    }
}
