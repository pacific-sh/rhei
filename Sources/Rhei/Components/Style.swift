import AppKit

/// The look, after Hundred Rabbits' Left: a small monospaced font, muted
/// greys, an 80-character column.
@MainActor
enum Style {
    static let fontSize: CGFloat = 13
    static let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    static let lineHeight: CGFloat = fontSize + 8

    static let charactersPerLine: CGFloat = 80
    static let columnWidth = ("0" as NSString).size(withAttributes: [.font: font]).width * charactersPerLine
    static let minSideMargin: CGFloat = 40
    static let topMargin: CGFloat = 48
    static let headerHeight: CGFloat = 38

    static let background = dynamicColor(light: 0xFAFAF8, dark: 0x191918)
    static let text = dynamicColor(light: 0x1E1E1C, dark: 0xE4E2DD)
    static let panel = dynamicColor(light: 0xFFFFFF, dark: 0x242422)

    static let selection = NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.08)
    }

    static var paragraphStyle: NSParagraphStyle {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.minimumLineHeight = lineHeight
        paragraphStyle.maximumLineHeight = lineHeight

        return paragraphStyle
    }

    static var textAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: text, .paragraphStyle: paragraphStyle]
    }

    private static func dynamicColor(light: Int, dark: Int) -> NSColor {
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
}

private extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}
