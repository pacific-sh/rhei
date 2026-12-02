// Draws the app icon and writes Resources/AppIcon.icns.
//   swift scripts/make-icon.swift
// A sheet of paper on the macOS icon grid: a few lines of text, and the
// timeline's column of dashes on the right with today darker.
import AppKit

func render(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let u = size / 1024

    // Body: 824 × 824 at (100, 100), corner radius 185, with the standard soft shadow.
    let body = NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185 * u, yRadius: 185 * u)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 28 * u
    shadow.shadowOffset = NSSize(width: 0, height: -12 * u)
    shadow.set()
    NSColor(white: 0.985, alpha: 1).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(white: 1, alpha: 1), ending: NSColor(white: 0.94, alpha: 1))!.draw(in: shape, angle: -90)

    // Lines of text.
    let ink = NSColor(white: 0.16, alpha: 1)
    let lines: [CGFloat] = [380, 250, 330, 190, 300]
    for (i, width) in lines.enumerated() {
        let y = 700 - CGFloat(i) * 88
        ink.withAlphaComponent(i == lines.count - 1 ? 1 : 0.72).setFill()
        NSBezierPath(roundedRect: NSRect(x: 210 * u, y: y * u, width: width * u, height: 30 * u), xRadius: 15 * u, yRadius: 15 * u).fill()
    }

    // The timeline: short dashes on the right, the last one (now) darker.
    for i in 0..<12 {
        let y = 760 - CGFloat(i) * 44
        let now = i == 11
        NSColor(white: now ? 0.2 : 0.78, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 720 * u, y: y * u, width: 92 * u, height: 12 * u), xRadius: 6 * u, yRadius: 6 * u).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try render(CGFloat(points * scale)).representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appending(path: "Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Resources/AppIcon.icns" : "iconutil failed")
