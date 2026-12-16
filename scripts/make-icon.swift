// Draws the app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift [--png <path to also save the 1024 px PNG>]
import AppKit

let blue = NSColor(srgbRed: 0x2F / 255, green: 0x7B / 255, blue: 0xF6 / 255, alpha: 1)
let grid: CGFloat = 24
let lineWidth: CGFloat = 2.2
// Fraction of the rounded square the mark spans, stroke included.
let markSpan: CGFloat = 0.56

/// Same geometry as MenuGlyph.listening, on a 24-unit grid, y down.
func listeningMark() -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 7, y: 4))
    path.line(to: NSPoint(x: 17, y: 4))
    path.appendArc(from: NSPoint(x: 21, y: 4), to: NSPoint(x: 21, y: 8), radius: 4)
    path.line(to: NSPoint(x: 21, y: 13))
    path.appendArc(from: NSPoint(x: 21, y: 17), to: NSPoint(x: 17, y: 17), radius: 4)
    path.line(to: NSPoint(x: 11, y: 17))
    path.line(to: NSPoint(x: 6.5, y: 20.5))
    // Tail edge meets the corner arc where the arc crosses x = 6.5.
    let joinY = 13 + (16 - 0.25).squareRoot()
    path.line(to: NSPoint(x: 6.5, y: joinY))
    path.appendArc(
        withCenter: NSPoint(x: 7, y: 13), radius: 4,
        startAngle: atan2(joinY - 13, -0.5) * 180 / .pi, endAngle: 180, clockwise: false)
    path.line(to: NSPoint(x: 3, y: 8))
    path.appendArc(from: NSPoint(x: 3, y: 4), to: NSPoint(x: 7, y: 4), radius: 4)
    path.close()
    for (x, top, bottom) in [(8.5, 9.2, 11.8), (12, 7.4, 13.6), (15.5, 9.2, 11.8)] as [(CGFloat, CGFloat, CGFloat)] {
        path.move(to: NSPoint(x: x, y: top))
        path.line(to: NSPoint(x: x, y: bottom))
    }
    return path
}

/// Renders the icon at `pixels` square.
func renderIcon(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    let side = CGFloat(pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high

    // Standard macOS icon grid: an 824/1024 rounded square, corner radius 22.5% of its side.
    let squareSide = side * 824 / 1024
    let inset = (side - squareSide) / 2
    let square = NSRect(x: inset, y: inset, width: squareSide, height: squareSide)
    let radius = squareSide * 0.225
    blue.setFill()
    NSBezierPath(roundedRect: square, xRadius: radius, yRadius: radius).fill()

    // Mark bounds on the grid, stroke included: x 3...21, y 4...20.5.
    let half = lineWidth / 2
    let markBounds = NSRect(x: 3 - half, y: 4 - half, width: 18 + lineWidth, height: 16.5 + lineWidth)
    let unit = squareSide * markSpan / markBounds.width
    // Centre the mark and flip the grid's y axis into AppKit's.
    var transform = AffineTransform(translationByX: side / 2, byY: side / 2)
    transform.scale(x: unit, y: -unit)
    transform.translate(x: -markBounds.midX, y: -markBounds.midY)

    let mark = listeningMark()
    mark.transform(using: transform)
    mark.lineWidth = lineWidth * unit
    mark.lineCapStyle = .round
    mark.lineJoinStyle = .round
    NSColor.white.setStroke()
    mark.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func writePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encoding failed"])
    }
    try data.write(to: url)
}

let args = CommandLine.arguments
var extraPNG: URL?
if let flag = args.firstIndex(of: "--png"), flag + 1 < args.count {
    extraPNG = URL(fileURLWithPath: args[flag + 1])
}

let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let output = scriptDir.deletingLastPathComponent().appendingPathComponent("Resources/AppIcon.icns")
let fm = FileManager.default
let tempDir = fm.temporaryDirectory.appendingPathComponent("sayhey-icon-\(UUID().uuidString)")
let iconset = tempDir.appendingPathComponent("AppIcon.iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tempDir) }

for base in [16, 32, 128, 256, 512] {
    try writePNG(renderIcon(pixels: base), to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try writePNG(renderIcon(pixels: base * 2), to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
if let extraPNG {
    try writePNG(renderIcon(pixels: 1024), to: extraPNG)
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", output.path, iconset.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed\n".data(using: .utf8)!)
    exit(1)
}
print("Wrote \(output.path)")
