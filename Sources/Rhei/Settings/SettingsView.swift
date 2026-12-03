import SwiftUI

struct SettingsView: View {
    let sync: NoteSync

    var body: some View {
        Form {
            SyncSettings(sync: sync)
            AppearanceSettings()
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
