import AppKit

/// The app's mark: a speech bubble whose contents show what the listener is doing.
enum MenuGlyph: CaseIterable {
    case listening, paused, matched, problem

    /// Drawn on a 24-unit grid, y down.
    private static let grid: CGFloat = 24
    private static let lineWidth: CGFloat = 1.8

    var defaultDescription: String {
        switch self {
        case .listening: return "Listening"
        case .paused: return "Not listening"
        case .matched: return "Heard it"
        case .problem: return "Needs attention"
        }
    }

    /// A vector template image, redrawn at whatever scale it is shown.
    func image(size: CGFloat = 18, description: String? = nil) -> NSImage {
        let glyph = self
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let scale = rect.width / MenuGlyph.grid
            let transform = AffineTransform(scaleByX: scale, byY: scale)
            NSColor.black.set()

            let strokes = MenuGlyph.bubble()
            strokes.append(glyph.contents())
            strokes.transform(using: transform)
            strokes.lineWidth = MenuGlyph.lineWidth * scale
            strokes.lineCapStyle = .round
            strokes.lineJoinStyle = .round
            strokes.stroke()

            let radius = MenuGlyph.lineWidth / 2 * scale
            for dot in glyph.dots() {
                let center = transform.transform(dot)
                NSBezierPath(ovalIn: NSRect(
                    x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description ?? defaultDescription
        return image
    }

    /// Rounded rectangle with its tail at the bottom left.
    private static func bubble() -> NSBezierPath {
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
        return path
    }

    private func contents() -> NSBezierPath {
        let path = NSBezierPath()
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            path.move(to: NSPoint(x: x1, y: y1))
            path.line(to: NSPoint(x: x2, y: y2))
        }
        switch self {
        case .listening:
            line(8.5, 9.2, 8.5, 11.8)
            line(12, 7.4, 12, 13.6)
            line(15.5, 9.2, 15.5, 11.8)
        case .paused:
            break
        case .matched:
            path.move(to: NSPoint(x: 8.6, y: 10.6))
            path.line(to: NSPoint(x: 11, y: 13))
            path.line(to: NSPoint(x: 15.6, y: 8.2))
        case .problem:
            line(12, 7.4, 12, 11.2)
        }
        return path
    }

    private func dots() -> [NSPoint] {
        switch self {
        case .paused: return [NSPoint(x: 8.5, y: 10.5), NSPoint(x: 12, y: 10.5), NSPoint(x: 15.5, y: 10.5)]
        case .problem: return [NSPoint(x: 12, y: 13.5)]
        case .listening, .matched: return []
        }
    }
}
