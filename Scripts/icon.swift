import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fatalError("Specify an iconset directory.")
}

let output = URL(
    fileURLWithPath: CommandLine.arguments[1],
    isDirectory: true
)

func generateIcon(pixels: Int, filename: String) throws {
    let s = CGFloat(pixels)

    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("Unable to create icon bitmap.")
    }

    bitmap.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()

    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Unable to create icon context.")
    }

    NSGraphicsContext.current = context

    let rect = NSRect(
        x: s * 0.09,
        y: s * 0.09,
        width: s * 0.82,
        height: s * 0.82
    )

    let shape = NSBezierPath(
        roundedRect: rect,
        xRadius: s * 0.19,
        yRadius: s * 0.19
    )

    NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.18, alpha: 1).setFill()
    shape.fill()

    // An arrow that goes round and comes back: removed, and can be put back.
    let centre = NSPoint(x: s * 0.5, y: s * 0.47)
    let radius = s * 0.21
    let arc = NSBezierPath()
    arc.appendArc(withCenter: centre, radius: radius, startAngle: 90, endAngle: 180, clockwise: true)
    arc.lineWidth = s * 0.075
    arc.lineCapStyle = .round
    NSColor(calibratedRed: 1, green: 0.55, blue: 0.26, alpha: 1).set()
    arc.stroke()

    let head = NSBezierPath()
    let top = centre.y + radius
    head.move(to: NSPoint(x: centre.x - s * 0.15, y: top))
    head.line(to: NSPoint(x: centre.x + s * 0.01, y: top + s * 0.11))
    head.line(to: NSPoint(x: centre.x + s * 0.01, y: top - s * 0.11))
    head.close()
    head.fill()

    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(
        using: .png,
        properties: [:]
    ) else {
        fatalError("Unable to encode icon.")
    }

    try data.write(to: output.appendingPathComponent(filename))
}

for points in [16, 32, 128, 256, 512] {
    try generateIcon(
        pixels: points,
        filename: "icon_\(points)x\(points).png"
    )

    try generateIcon(
        pixels: points * 2,
        filename: "icon_\(points)x\(points)@2x.png"
    )
}
