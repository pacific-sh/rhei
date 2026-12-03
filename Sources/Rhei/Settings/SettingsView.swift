import SwiftUI

struct SettingsView: View {
    let store: NoteStore

    var body: some View {
        Form {
            SyncSettings(store: store)
            AppearanceSettings()
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
