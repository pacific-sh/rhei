import SwiftUI

/// ⌘, : GitHub account, repository and sync status; how often to sync;
/// appearance.
struct SettingsView: View {
    let model: AppModel

    var body: some View {
        Form {
            SyncSettings(model: model)
            AppearanceSettings()
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
