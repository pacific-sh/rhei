// Builds the app icon from the drawings:
//   Resources/icon-source.png      -> Resources/AppIcon.icns (Finder, Launchpad, Dock)
//   Resources/icon-source-dark.png -> Resources/AppIcon-Dark.png (Dock, while dark)
//   swift scripts/make-icon.swift
// Each drawing is the tile edge to edge, on any background; it is found by its
// blue paper and placed on the macOS icon grid (824 of 1024, rounded corners,
// soft shadow) with clear margins.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

struct Drawing {
    let image: NSImage
    let rep: NSBitmapImageRep
    /// Where the tile sits, in pixels from the top left.
    let tile: NSRect
    /// Its paper, to fill any gap at the rounded corners.
    let paper: NSColor

    init(_ path: String) {
        let image = NSImage(contentsOf: root.appending(path: path))!
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
        func isPaper(_ x: Int, _ y: Int) -> Bool {
            guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { return false }
            return c.blueComponent > 0.25 && c.blueComponent > c.redComponent + 0.12
        }
        // Along the middle row and column the tile's edges are straight.
        let xs = (0..<w).filter { isPaper($0, h / 2) }, ys = (0..<h).filter { isPaper(w / 2, $0) }
        let tile = NSRect(x: xs.first!, y: ys.first!, width: xs.last! - xs.first! + 1, height: ys.last! - ys.first! + 1)
        self.image = image
        self.rep = bitmap
        self.tile = tile
        self.paper = bitmap.colorAt(x: Int(tile.minX) + 12, y: Int(tile.midY)) ?? .blue
        print(path, "tile", tile)
    }
}

let light = Drawing("Resources/icon-source.png")
let dark = Drawing("Resources/icon-source-dark.png")

func render(_ size: CGFloat, _ drawing: Drawing = light) -> NSBitmapImageRep {
    let source = drawing.image, sourceRep = drawing.rep, tile = drawing.tile, paper = drawing.paper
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
    paper.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    // Source rect in the image's own (bottom-up) points.
    let scale = source.size.width / CGFloat(sourceRep.pixelsWide)
    let from = NSRect(x: tile.minX * scale, y: (CGFloat(sourceRep.pixelsHigh) - tile.maxY) * scale,
                      width: tile.width * scale, height: tile.height * scale)
    source.draw(in: body, from: from, operation: .sourceOver, fraction: 1)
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
try render(1024, dark).representation(using: .png, properties: [:])!.write(to: root.appending(path: "Resources/AppIcon-Dark.png"))
if CommandLine.arguments.count > 2 {
    try render(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appending(path: "Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Resources/AppIcon.icns" : "iconutil failed")
