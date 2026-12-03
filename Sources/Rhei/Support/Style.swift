import AppKit
import SwiftUI

/// The look, after Hundred Rabbits' Left: a small monospaced font, muted
/// greys, an 80-character column.
@MainActor
enum Style {
    static let fontSize: CGFloat = 13
    static let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    /// Left's line height: the font size plus 8.
    static let lineHeight: CGFloat = fontSize + 8
    static let column: CGFloat = ("0" as NSString).size(withAttributes: [.font: font]).width * 80
    /// Wide enough to keep text clear of the timeline on the right.
    static let minSideMargin: CGFloat = 40
    static let topMargin: CGFloat = 48
    /// The title bar: moves the window and holds its buttons. Shorter than
    /// the top margin, so text at rest never sits in it.
    static let header: CGFloat = 38

    /// Warm paper in light mode, near-black in dark; the text is softened in
    /// dark so it does not glare.
    static let background = dynamic(light: 0xFAFAF8, dark: 0x191918)
    static let text = dynamic(light: 0x1E1E1C, dark: 0xE4E2DD)
    /// Floating panels sit a step above the page.
    static let panel = dynamic(light: 0xFFFFFF, dark: 0x242422)
    static let selection = NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.08)
    }

    private static func dynamic(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }

    static var paragraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        return style
    }

    static var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: text, .paragraphStyle: paragraph]
    }
}

private extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

// MARK: - The same palette in SwiftUI

@MainActor
extension Color {
    static let page = Color(nsColor: Style.background)
    static let ink = Color(nsColor: Style.text)
    static let panel = Color(nsColor: Style.panel)
}

extension View {
    /// The panel colour with a hairline border, for what floats above the page.
    func floating(in shape: some InsettableShape, shadow: Bool = false) -> some View {
        background {
            if shadow {
                shape.fill(Color.panel).shadow(color: .black.opacity(0.15), radius: 20, y: 8)
            } else {
                shape.fill(Color.panel)
            }
        }
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}
