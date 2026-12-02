// Builds Resources/AppIcon.icns from the photograph in Resources/icon-source.png:
// a square around the centre of the ripples, on the macOS icon grid (824 of
// 1024, rounded corners, soft shadow) with clear margins.
//   swift scripts/make-icon.swift [repo-root] [preview.png]
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let photo = NSImage(contentsOf: root.appending(path: "Resources/icon-source.png"))!
let pixels = NSBitmapImageRep(data: photo.tiffRepresentation!)!
/// The ripples' centre, as a fraction of the photo from the top left, and the
/// square's side as a fraction of its width.
let centre = CGPoint(x: 0.565, y: 0.52)
let side: CGFloat = 0.62

func render(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    context.imageInterpolation = .high
    NSGraphicsContext.current = context
    let u = size / 1024
    let body = NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185 * u, yRadius: 185 * u)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 28 * u
    shadow.shadowOffset = NSSize(width: 0, height: -12 * u)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    let w = CGFloat(pixels.pixelsWide), h = CGFloat(pixels.pixelsHigh)
    let scale = photo.size.width / w
    let s = side * w
    let from = NSRect(x: (centre.x * w - s / 2) * scale, y: (h - centre.y * h - s / 2) * scale, width: s * scale, height: s * scale)
    photo.draw(in: body, from: from, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = factor == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try render(CGFloat(points * factor)).representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}
if CommandLine.arguments.count > 2 {
    try render(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appending(path: "Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Resources/AppIcon.icns" : "iconutil failed")
