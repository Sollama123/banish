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

    let gradient = NSGradient(
        starting: NSColor(
            calibratedRed: 0.66,
            green: 0.48,
            blue: 1,
            alpha: 1
        ),
        ending: NSColor(
            calibratedRed: 0.32,
            green: 0.12,
            blue: 0.82,
            alpha: 1
        )
    )

    gradient?.draw(in: shape, angle: -60)

    NSColor.white.withAlphaComponent(0.24).setStroke()
    shape.lineWidth = max(1, s * 0.008)
    shape.stroke()

    func sparkle(x: CGFloat, y: CGFloat, radius: CGFloat) {
        let path = NSBezierPath()
        let r = radius

        path.move(to: NSPoint(x: x, y: y + r))

        path.curve(
            to: NSPoint(x: x + r, y: y),
            controlPoint1: NSPoint(x: x + r * 0.12, y: y + r * 0.25),
            controlPoint2: NSPoint(x: x + r * 0.25, y: y + r * 0.12)
        )

        path.curve(
            to: NSPoint(x: x, y: y - r),
            controlPoint1: NSPoint(x: x + r * 0.25, y: y - r * 0.12),
            controlPoint2: NSPoint(x: x + r * 0.12, y: y - r * 0.25)
        )

        path.curve(
            to: NSPoint(x: x - r, y: y),
            controlPoint1: NSPoint(x: x - r * 0.12, y: y - r * 0.25),
            controlPoint2: NSPoint(x: x - r * 0.25, y: y - r * 0.12)
        )

        path.curve(
            to: NSPoint(x: x, y: y + r),
            controlPoint1: NSPoint(x: x - r * 0.25, y: y + r * 0.12),
            controlPoint2: NSPoint(x: x - r * 0.12, y: y + r * 0.25)
        )

        path.close()
        NSColor.white.setFill()
        path.fill()
    }

    sparkle(x: s * 0.46, y: s * 0.45, radius: s * 0.25)
    sparkle(x: s * 0.68, y: s * 0.69, radius: s * 0.102)
    sparkle(x: s * 0.29, y: s * 0.70, radius: s * 0.052)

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
