import AppKit

// Draws the Readle app icon (an open book on a blue tile) into a macOS iconset.
// Usage: swift Scripts/make-icon.swift <output.iconset>

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    fputs("usage: swift Scripts/make-icon.swift <output.iconset>\n", stderr)
    exit(2)
}
let iconset = URL(fileURLWithPath: arguments[1])
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(pixels: Int) -> Data {
    let side = CGFloat(pixels)
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext

    let tile = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 0.09, dy: side * 0.09)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    tilePath.addClip()
    let colors = [
        NSColor(calibratedRed: 0.50, green: 0.77, blue: 1.00, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.09, green: 0.40, blue: 0.94, alpha: 1).cgColor,
    ] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: tile.midX, y: tile.maxY), end: CGPoint(x: tile.midX, y: tile.minY), options: [])

    let center = CGPoint(x: tile.midX, y: tile.midY)
    let halfWidth = tile.width * 0.36
    func page(mirrored: Bool) -> NSBezierPath {
        let sign: CGFloat = mirrored ? -1 : 1
        let path = NSBezierPath()
        path.move(to: NSPoint(x: center.x, y: center.y + tile.height * 0.08))
        path.curve(to: NSPoint(x: center.x + sign * halfWidth, y: center.y + tile.height * 0.26),
                   controlPoint1: NSPoint(x: center.x + sign * halfWidth * 0.45, y: center.y + tile.height * 0.19),
                   controlPoint2: NSPoint(x: center.x + sign * halfWidth * 0.80, y: center.y + tile.height * 0.28))
        path.line(to: NSPoint(x: center.x + sign * halfWidth, y: center.y - tile.height * 0.24))
        path.curve(to: NSPoint(x: center.x, y: center.y - tile.height * 0.06),
                   controlPoint1: NSPoint(x: center.x + sign * halfWidth * 0.70, y: center.y - tile.height * 0.26),
                   controlPoint2: NSPoint(x: center.x + sign * halfWidth * 0.35, y: center.y - tile.height * 0.14))
        path.close()
        return path
    }
    NSColor.white.withAlphaComponent(0.97).setFill()
    page(mirrored: false).fill()
    page(mirrored: true).fill()

    for page_half in [false, true] {
        let sign: CGFloat = page_half ? -1 : 1
        for (index, offset) in [0.10, 0.015].enumerated() {
            let line = NSBezierPath()
            let y = center.y + tile.height * CGFloat(offset)
            line.move(to: NSPoint(x: center.x + sign * tile.width * 0.055, y: y))
            line.line(to: NSPoint(x: center.x + sign * tile.width * (index == 0 ? 0.27 : 0.24), y: y))
            line.lineWidth = max(1, side * 0.016)
            line.lineCapStyle = .round
            NSColor(calibratedRed: 0.09, green: 0.40, blue: 0.94, alpha: 0.55).setStroke()
            line.stroke()
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let entries: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for entry in entries {
    try render(pixels: entry.pixels).write(to: iconset.appendingPathComponent("\(entry.name).png"))
}
