import SwiftUI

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
