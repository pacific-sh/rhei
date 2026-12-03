import AppKit

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static var chosen: Appearance {
        let savedChoice = UserDefaults.standard.string(forKey: Preferences.appearance)

        return savedChoice.flatMap(Appearance.init(rawValue:)) ?? .system
    }

    var id: Self { self }
    var title: String { rawValue.capitalized }

    @MainActor
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
