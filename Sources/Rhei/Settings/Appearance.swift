import AppKit

/// Follow the system, or keep Rhei light or dark.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    /// The one chosen in Settings.
    static var chosen: Appearance {
        UserDefaults.standard.string(forKey: Preferences.appearance).flatMap(Appearance.init(rawValue:)) ?? .system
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
