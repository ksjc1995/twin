// Writes the pictures that the film uses to icons/: app icons from this Mac and system symbols in white.
// Run after an icon change: swift export-icons.swift
import AppKit

let side = 512

func write(_ name: String, _ draw: (NSRect) -> Void) {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(NSRect(x: 0, y: 0, width: side, height: side))
    NSGraphicsContext.current?.flushGraphics()
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icons/\(name).png"))
}

try FileManager.default.createDirectory(atPath: "icons", withIntermediateDirectories: true)
for app in ["ChatGPT", "Claude"] {
    let icon = NSWorkspace.shared.icon(forFile: "/Applications/\(app).app")
    write(app) { icon.draw(in: $0) }
}
let symbols = ["terminal", "plus", "gearshape", "ellipsis", "person.fill", "apple.logo", "wifi", "battery.100", "switch.2", "chevron.up.chevron.down", "magnifyingglass"]
for name in symbols {
    let style = NSImage.SymbolConfiguration(pointSize: 300, weight: .medium).applying(.init(paletteColors: [.white]))
    let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(style)!
    let scale = min(CGFloat(side) / symbol.size.width, CGFloat(side) / symbol.size.height)
    let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
    write(name) { symbol.draw(in: NSRect(x: ($0.width - size.width) / 2, y: ($0.height - size.height) / 2, width: size.width, height: size.height)) }
}
