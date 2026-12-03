import SwiftUI

@main
struct RheiApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours

    /// While Rhei is in front, how often it looks for changes from other
    /// devices. Looking costs nothing when there are none, and pulling never
    /// commits.
    private static let pullInterval: Duration = .seconds(10 * 60)

    private var model: AppModel { delegate.model }

    var body: some Scene {
        Window("Rhei", id: "main") {
            ContentView(model: model)
                .background(WindowStyle())
                // Versions are saved and pushed at launch, on quit, on ⌘S, and
                // every few hours while the window is open. Typing only writes
                // the file, so nothing is lost in between.
                .task(id: syncHours) {
                    let hours = syncHours > 0 ? syncHours : Preferences.defaultSyncHours
                    await every(.seconds(hours * 3600)) {
                        if model.isLoaded { _ = await model.saveNow().result }
                    }
                }
                .task {
                    await every(Self.pullInterval) {
                        if NSApp.isActive { await model.pull() }
                    }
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

/// Runs `action` every `interval`, until the task it is in is cancelled.
@MainActor
private func every(_ interval: Duration, _ action: () async -> Void) async {
    while true {
        do { try await Task.sleep(for: interval) } catch { return }
        await action()
    }
}
