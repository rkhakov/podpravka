// Draws the app icon: a squircle with a soft gradient and a white brush mark.
// Usage: swift scripts/make-icon.swift <output.png>
import AppKit

let side: CGFloat = 1024
let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
    let inset: CGFloat = 100
    let body = NSRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor.white.setFill()
    shape.fill()
    NSGraphicsContext.current?.restoreGraphicsState()

    NSGradient(colors: [
        NSColor(srgbRed: 1.0, green: 0.42, blue: 0.36, alpha: 1),
        NSColor(srgbRed: 0.98, green: 0.36, blue: 0.62, alpha: 1),
        NSColor(srgbRed: 0.45, green: 0.38, blue: 0.98, alpha: 1),
    ])!.draw(in: shape, angle: -55)

    let stroke = NSBezierPath()
    stroke.move(to: NSPoint(x: 290, y: 330))
    stroke.curve(to: NSPoint(x: 730, y: 640), controlPoint1: NSPoint(x: 430, y: 690), controlPoint2: NSPoint(x: 560, y: 300))
    stroke.lineWidth = 92
    stroke.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.95).setStroke()
    stroke.stroke()

    let dot = NSBezierPath(ovalIn: NSRect(x: 655, y: 255, width: 110, height: 110))
    NSColor.white.withAlphaComponent(0.6).setFill()
    dot.fill()
    return true
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
