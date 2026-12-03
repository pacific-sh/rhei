import SwiftUI

struct AppearanceSettings: View {
    @AppStorage(Preferences.appearance) private var appearance = Appearance.system

    var body: some View {
        Section("Appearance") {
            Picker("Theme", selection: $appearance) {
                ForEach(Appearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { appearance.apply() }
        }
    }
}
