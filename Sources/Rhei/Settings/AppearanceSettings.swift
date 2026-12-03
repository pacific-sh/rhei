import SwiftUI

struct AppearanceSettings: View {
    @AppStorage(Preferences.appearance) private var appearance = Appearance.system

    var body: some View {
        Section("Appearance") {
            Picker("Theme", selection: $appearance) {
                ForEach(Appearance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { appearance.apply() }
        }
    }
}
