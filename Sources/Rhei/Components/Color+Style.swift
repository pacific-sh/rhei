import SwiftUI

/// The palette for SwiftUI views.
@MainActor
extension Color {
    static let page = Color(nsColor: Style.background)
    static let ink = Color(nsColor: Style.text)
    static let panel = Color(nsColor: Style.panel)
}
