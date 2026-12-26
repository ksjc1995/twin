// Draws Twin's app icon and writes AppIcon.icns. Run after a design change: swift make-icon.swift
// Two overlapping windows, the same app twice: the back one is an outline, the front one is solid.
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: size, height: size), xRadius: radius, yRadius: radius)
}

/// Draws in a 1024-point space, on Apple's icon grid (an 824-point tile with a 100-point margin).
/// `scale` is for the shadow only: a shadow ignores the drawing transform.
func draw(scale: CGFloat) {
    let tile = rounded(100, 100, 824, 185)
    NSGraphicsContext.saveGraphicsState()
    let drop = NSShadow()
    drop.shadowColor = color(0x000000, 0.3)
    drop.shadowBlurRadius = 24 * scale
    drop.shadowOffset = NSSize(width: 0, height: -10 * scale)
    drop.set()
    color(0x3B37C9).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0x2A2A9E), ending: color(0x6A5CF5))!.draw(in: tile, angle: 90)

    // Back window, top left.
    let back = rounded(254, 402, 368, 92)
    color(0xFFFFFF, 0.22).setFill()
    back.fill()
    back.lineWidth = 36
    color(0xFFFFFF, 0.92).setStroke()
    back.stroke()

    // A gap in the tile's color keeps the two windows apart at small sizes.
    NSGraphicsContext.saveGraphicsState()
    rounded(366, 218, 440, 128).addClip()
    NSGradient(starting: color(0x2A2A9E), ending: color(0x6A5CF5))!.draw(in: tile, angle: 90)
    NSGraphicsContext.restoreGraphicsState()

    // Front window, bottom right.
    let front = rounded(402, 254, 368, 92)
    NSGradient(starting: color(0xFFB45C), ending: color(0xFFE08A))!.draw(in: front, angle: 90)
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Twin-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let fit = NSAffineTransform()
        fit.scale(by: CGFloat(pixels) / 1024)
        fit.concat()
        draw(scale: CGFloat(pixels) / 1024)
        NSGraphicsContext.current?.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try image.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", "AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
exit(tool.terminationStatus)
