import SwiftUI

@main
struct RheiApp: App {
    private static let pullInterval: Duration = .seconds(10 * 60)

    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours

    private var pushInterval: Duration {
        let hours = syncHours > 0 ? syncHours : Preferences.defaultSyncHours

        return .seconds(hours * 3600)
    }

    var body: some Scene {
        Window("Rhei", id: "main") {
            ContentView(note: delegate.note, sync: delegate.sync, navigation: delegate.navigation)
                .background(QuietTitleBar())
                .task(id: syncHours) {
                    await repeatEvery(pushInterval) {
                        await pushIfLoaded()
                    }
                }
                .task {
                    await repeatEvery(Self.pullInterval) {
                        await pullWhileInFront()
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandGroup(replacing: .saveItem) {
                Button("Save") { delegate.sync.saveNow() }
                    .keyboardShortcut("s")
            }

            CommandGroup(replacing: .textEditing) {
                Button("Search") { delegate.navigation.openSearch() }
                    .keyboardShortcut("f")
            }
        }

        Settings {
            SettingsView(sync: delegate.sync)
        }
    }

    private func pushIfLoaded() async {
        guard delegate.note.isLoaded else { return }

        _ = await delegate.sync.saveNow().result
    }

    private func pullWhileInFront() async {
        guard NSApp.isActive else { return }

        await delegate.sync.pullRemoteChanges()
    }
}

@MainActor
private func repeatEvery(_ interval: Duration, _ action: () async -> Void) async {
    while true {
        do {
            try await Task.sleep(for: interval)
        } catch {
            return
        }

        await action()
    }
}
