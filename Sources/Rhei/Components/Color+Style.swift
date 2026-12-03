import SwiftUI

@MainActor
extension Color {
    static let page = Color(nsColor: Style.background)
    static let ink = Color(nsColor: Style.text)
    static let panel = Color(nsColor: Style.panel)
    static let hairline = Color(nsColor: .separatorColor)
}
