// Generates promo/assets/scene.png: a glossy cartoon rocket on a sunset landscape.
// Build: swiftc -O make-picture.swift -o /tmp/make-picture && /tmp/make-picture <out.png>
import AppKit
import CoreImage

let W = 1200, H = 800
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: srgb, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}

func makeContext() -> CGContext {
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: srgb,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Top-left origin so coordinates read like the picture.
    ctx.translateBy(x: 0, y: CGFloat(H))
    ctx.scaleBy(x: 1, y: -1)
    return ctx
}

func linear(_ ctx: CGContext, _ g: CGGradient, _ a: CGPoint, _ b: CGPoint) {
    ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func radial(_ ctx: CGContext, _ g: CGGradient, _ c: CGPoint, _ r: CGFloat, scaleY: CGFloat = 1) {
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y)
    ctx.scaleBy(x: 1, y: scaleY)
    ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: r, options: [])
    ctx.restoreGState()
}

func blurred(_ image: CGImage, _ radius: Double) -> CGImage {
    let ci = CIImage(cgImage: image).clampedToExtent().applyingGaussianBlur(sigma: radius)
        .cropped(to: CGRect(x: 0, y: 0, width: W, height: H))
    return CIContext(options: [.workingColorSpace: srgb]).createCGImage(ci, from: ci.extent)!
}

// MARK: Background

func hill(_ ctx: CGContext, base: CGFloat, amp: CGFloat, freq: CGFloat, phase: CGFloat, color: CGColor) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0, y: CGFloat(H)))
    for x in stride(from: 0, through: W, by: 8) {
        let fx = CGFloat(x)
        let y = base - amp * sin(fx * freq + phase) - amp * 0.45 * sin(fx * freq * 2.3 + phase * 1.7)
        p.addLine(to: CGPoint(x: fx, y: y))
    }
    p.addLine(to: CGPoint(x: CGFloat(W), y: CGFloat(H)))
    p.closeSubpath()
    ctx.addPath(p)
    ctx.setFillColor(color)
    ctx.fillPath()
}

func cloud(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ tint: UInt32, _ a: CGFloat) {
    let puffs: [(CGFloat, CGFloat, CGFloat)] = [(-70, 8, 46), (-25, -14, 60), (30, -4, 54), (78, 10, 40), (5, 18, 58)]
    for (dx, dy, r) in puffs {
        radial(ctx, gradient([(0, rgb(tint, a)), (0.55, rgb(tint, a * 0.8)), (1, rgb(tint, 0))]),
               CGPoint(x: x + dx * s, y: y + dy * s), r * s * 1.25, scaleY: 0.62)
    }
}

func drawBackground() -> CGImage {
    let ctx = makeContext()
    linear(ctx, gradient([(0, rgb(0x241f5c)), (0.32, rgb(0x5b3f97)), (0.55, rgb(0xc15f9a)),
                          (0.72, rgb(0xf3857f)), (0.82, rgb(0xffc07f))]),
           CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 640))
    // Sun low on the right, with a wide warm glow.
    let sun = CGPoint(x: 905, y: 505)
    radial(ctx, gradient([(0, rgb(0xffe6a8, 0.85)), (0.35, rgb(0xffa66e, 0.35)), (1, rgb(0xff8a6e, 0))]), sun, 460)
    radial(ctx, gradient([(0, rgb(0xfffbe8)), (0.7, rgb(0xfff0c2)), (1, rgb(0xffe0a0, 0))]), sun, 62)
    // A few stars in the dark top.
    var rng = SplitMix(seed: 7)
    for _ in 0..<70 {
        let p = CGPoint(x: rng.unit() * CGFloat(W), y: rng.unit() * 230)
        let r = 0.8 + rng.unit() * 1.6
        ctx.setFillColor(rgb(0xffffff, 0.35 + rng.unit() * 0.5 * (1 - p.y / 260)))
        ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }
    cloud(ctx, 760, 250, 1.5, 0xffc3c9, 0.55)
    cloud(ctx, 1080, 330, 1.1, 0xffd0b8, 0.5)
    cloud(ctx, 150, 330, 1.2, 0xf2a6c4, 0.42)
    cloud(ctx, 560, 400, 0.9, 0xffc8a8, 0.45)
    hill(ctx, base: 560, amp: 22, freq: 0.006, phase: 1.0, color: rgb(0xe9949f))
    hill(ctx, base: 590, amp: 26, freq: 0.0045, phase: 3.1, color: rgb(0xb7679a))
    hill(ctx, base: 625, amp: 20, freq: 0.0052, phase: 0.2, color: rgb(0x7a4a8f))
    // Foreground ground plane.
    let ground = CGRect(x: 0, y: 650, width: W, height: H - 650)
    hill(ctx, base: 660, amp: 8, freq: 0.004, phase: 2.0, color: rgb(0x4b3577))
    ctx.saveGState()
    ctx.clip(to: ground)
    linear(ctx, gradient([(0, rgb(0x4b3577)), (1, rgb(0x231a45))]), CGPoint(x: 0, y: 650), CGPoint(x: 0, y: 800))
    ctx.restoreGState()
    // Warm sun bounce on the ground to the right.
    radial(ctx, gradient([(0, rgb(0xff9f7a, 0.35)), (1, rgb(0xff9f7a, 0))]), CGPoint(x: 900, y: 690), 380, scaleY: 0.25)
    return blurred(ctx.makeImage()!, 4)
}

// MARK: Rocket

let cx: CGFloat = 420
let noseY: CGFloat = 195, bodyBottom: CGFloat = 575, groundY: CGFloat = 628

func bodyPath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx, y: noseY))
    p.addCurve(to: CGPoint(x: cx + 88, y: 400), control1: CGPoint(x: cx + 62, y: noseY + 30), control2: CGPoint(x: cx + 92, y: 300))
    p.addCurve(to: CGPoint(x: cx + 60, y: bodyBottom), control1: CGPoint(x: cx + 86, y: 480), control2: CGPoint(x: cx + 78, y: 540))
    p.addQuadCurve(to: CGPoint(x: cx - 60, y: bodyBottom), control: CGPoint(x: cx, y: bodyBottom + 14))
    p.addCurve(to: CGPoint(x: cx - 88, y: 400), control1: CGPoint(x: cx - 78, y: 540), control2: CGPoint(x: cx - 86, y: 480))
    p.addCurve(to: CGPoint(x: cx, y: noseY), control1: CGPoint(x: cx - 92, y: 300), control2: CGPoint(x: cx - 62, y: noseY + 30))
    p.closeSubpath()
    return p
}

/// Horizontal cylinder shading: cool shadow left, highlight, then warm sunset rim on the right.
func cylinder(_ ctx: CGContext, dark: UInt32, base: UInt32, light: UInt32, shade: UInt32, x0: CGFloat, x1: CGFloat) {
    linear(ctx, gradient([(0, rgb(dark)), (0.2, rgb(base)), (0.36, rgb(light)), (0.62, rgb(base)),
                          (0.86, rgb(shade)), (0.95, rgb(0xff9a72)), (1, rgb(0xffc49a))]),
           CGPoint(x: x0, y: 0), CGPoint(x: x1, y: 0))
}

func band(top: CGFloat, bottom: CGFloat, curve: CGFloat) -> CGPath {
    // A ring around the body, with elliptical edges for a 3D look.
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx - 120, y: top))
    p.addQuadCurve(to: CGPoint(x: cx + 120, y: top), control: CGPoint(x: cx, y: top + curve))
    p.addLine(to: CGPoint(x: cx + 120, y: bottom))
    p.addQuadCurve(to: CGPoint(x: cx - 120, y: bottom), control: CGPoint(x: cx, y: bottom + curve))
    p.closeSubpath()
    return p
}

func fin(side: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx + side * 70, y: 430))
    p.addCurve(to: CGPoint(x: cx + side * 150, y: 585), control1: CGPoint(x: cx + side * 120, y: 455), control2: CGPoint(x: cx + side * 155, y: 520))
    p.addQuadCurve(to: CGPoint(x: cx + side * 128, y: groundY - 4), control: CGPoint(x: cx + side * 156, y: groundY - 4))
    p.addQuadCurve(to: CGPoint(x: cx + side * 56, y: 560), control: CGPoint(x: cx + side * 90, y: 590))
    p.closeSubpath()
    return p
}

func withClip(_ ctx: CGContext, _ path: CGPath, _ body: () -> Void) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    body()
    ctx.restoreGState()
}

func drawRocket(_ ctx: CGContext) {
    let red = (dark: UInt32(0x7a1533), base: UInt32(0xe2405a), light: UInt32(0xff8a8c), shade: UInt32(0xa82342))

    // Soft contact shadow and a wider ambient pool on the ground.
    radial(ctx, gradient([(0, rgb(0x120a24, 0.55)), (1, rgb(0x120a24, 0))]), CGPoint(x: cx + 10, y: groundY), 230, scaleY: 0.13)
    radial(ctx, gradient([(0, rgb(0x0a0518, 0.7)), (1, rgb(0x0a0518, 0))]), CGPoint(x: cx, y: groundY - 2), 120, scaleY: 0.12)

    // Side fins (behind the body).
    for side: CGFloat in [-1, 1] {
        withClip(ctx, fin(side: side)) {
            cylinder(ctx, dark: red.dark, base: red.base, light: red.light, shade: red.shade, x0: cx - 160, x1: cx + 160)
            linear(ctx, gradient([(0, rgb(0x2a0a24, 0.45)), (1, rgb(0x2a0a24, 0))]), CGPoint(x: cx + side * 60, y: 0), CGPoint(x: cx + side * 110, y: 0))
        }
    }

    // Nozzle.
    let nozzle = CGMutablePath()
    nozzle.move(to: CGPoint(x: cx - 40, y: bodyBottom - 4))
    nozzle.addLine(to: CGPoint(x: cx + 40, y: bodyBottom - 4))
    nozzle.addLine(to: CGPoint(x: cx + 56, y: groundY - 14))
    nozzle.addQuadCurve(to: CGPoint(x: cx - 56, y: groundY - 14), control: CGPoint(x: cx, y: groundY - 2))
    nozzle.closeSubpath()
    withClip(ctx, nozzle) {
        linear(ctx, gradient([(0, rgb(0x2b2838)), (0.35, rgb(0x8e8aa0)), (0.55, rgb(0x5a566c)), (0.9, rgb(0x2d2a3a)), (1, rgb(0xd98a6a))]),
               CGPoint(x: cx - 56, y: 0), CGPoint(x: cx + 56, y: 0))
        linear(ctx, gradient([(0, rgb(0x0e0b18, 0.6)), (1, rgb(0x0e0b18, 0))]), CGPoint(x: 0, y: bodyBottom), CGPoint(x: 0, y: bodyBottom + 20))
    }

    // Body.
    let body = bodyPath()
    withClip(ctx, body) {
        cylinder(ctx, dark: 0xb3a9cc, base: 0xeee8f4, light: 0xffffff, shade: 0xc2b6d6, x0: cx - 90, x1: cx + 90)
        // Belly band.
        do {
            withClip(ctx, band(top: 488, bottom: 512, curve: 18)) {
                cylinder(ctx, dark: red.dark, base: red.base, light: red.light, shade: red.shade, x0: cx - 90, x1: cx + 90)
            }
        }
        // Nose cone: everything above a curved seam.
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: cx - 120, y: 0))
        nose.addLine(to: CGPoint(x: cx + 120, y: 0))
        nose.addLine(to: CGPoint(x: cx + 120, y: 270))
        nose.addQuadCurve(to: CGPoint(x: cx - 120, y: 270), control: CGPoint(x: cx, y: 300))
        nose.closeSubpath()
        withClip(ctx, nose) {
            cylinder(ctx, dark: red.dark, base: red.base, light: red.light, shade: red.shade, x0: cx - 90, x1: cx + 90)
        }
        // Thin shadow under the nose seam.
        ctx.setStrokeColor(rgb(0x3a1030, 0.35))
        ctx.setLineWidth(3)
        ctx.move(to: CGPoint(x: cx - 120, y: 272))
        ctx.addQuadCurve(to: CGPoint(x: cx + 120, y: 272), control: CGPoint(x: cx, y: 302))
        ctx.strokePath()
        // Ambient occlusion toward the base.
        linear(ctx, gradient([(0, rgb(0x2a1a48, 0)), (1, rgb(0x2a1a48, 0.38))]), CGPoint(x: 0, y: 500), CGPoint(x: 0, y: bodyBottom + 6))
        // Glossy vertical specular streak.
        linear(ctx, gradient([(0, rgb(0xffffff, 0)), (0.5, rgb(0xffffff, 0.55)), (1, rgb(0xffffff, 0))]),
               CGPoint(x: cx - 52, y: 0), CGPoint(x: cx - 30, y: 0))
    }

    // Porthole: metal ring, glass, reflections.
    let wc = CGPoint(x: cx, y: 375)
    ctx.setFillColor(rgb(0x2a1a48, 0.25))
    ctx.fillEllipse(in: CGRect(x: wc.x - 52, y: wc.y - 48, width: 104, height: 104))
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: wc.x - 50, y: wc.y - 50, width: 100, height: 100))
    ctx.clip()
    linear(ctx, gradient([(0, rgb(0xf4f2fa)), (0.45, rgb(0x9b97b0)), (1, rgb(0x4a4560))]), CGPoint(x: wc.x - 40, y: wc.y - 50), CGPoint(x: wc.x + 40, y: wc.y + 50))
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: wc.x - 38, y: wc.y - 38, width: 76, height: 76))
    ctx.clip()
    radial(ctx, gradient([(0, rgb(0x6fe3ff)), (0.55, rgb(0x2a7fd6)), (1, rgb(0x16285e))]), CGPoint(x: wc.x - 10, y: wc.y - 12), 60)
    // Sunset reflected in the glass.
    radial(ctx, gradient([(0, rgb(0xffb08a, 0.7)), (1, rgb(0xffb08a, 0))]), CGPoint(x: wc.x + 22, y: wc.y + 26), 34)
    ctx.restoreGState()
    ctx.setFillColor(rgb(0xffffff, 0.85))
    ctx.fillEllipse(in: CGRect(x: wc.x - 24, y: wc.y - 26, width: 22, height: 14))
    ctx.setFillColor(rgb(0xffffff, 0.6))
    ctx.fillEllipse(in: CGRect(x: wc.x - 2, y: wc.y - 28, width: 8, height: 7))

    // Front fin.
    let front = CGMutablePath()
    front.move(to: CGPoint(x: cx, y: 455))
    front.addQuadCurve(to: CGPoint(x: cx + 16, y: groundY - 12), control: CGPoint(x: cx + 16, y: 500))
    front.addQuadCurve(to: CGPoint(x: cx - 16, y: groundY - 12), control: CGPoint(x: cx, y: groundY + 4))
    front.addQuadCurve(to: CGPoint(x: cx, y: 455), control: CGPoint(x: cx - 16, y: 500))
    front.closeSubpath()
    withClip(ctx, front) {
        linear(ctx, gradient([(0, rgb(0x6a1230)), (0.35, rgb(0xff7c84)), (0.6, rgb(0xd23a55)), (1, rgb(0x7a1533))]),
               CGPoint(x: cx - 16, y: 0), CGPoint(x: cx + 16, y: 0))
        linear(ctx, gradient([(0, rgb(0x1a0820, 0)), (1, rgb(0x1a0820, 0.45))]), CGPoint(x: 0, y: 560), CGPoint(x: 0, y: groundY))
    }
}

// MARK: Grain + output

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> CGFloat { CGFloat(next() >> 11) / CGFloat(1 << 53) }
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/scene.png"
let ctx = makeContext()
ctx.saveGState()
ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
ctx.draw(drawBackground(), in: CGRect(x: 0, y: 0, width: W, height: H))
ctx.restoreGState()
drawRocket(ctx)

// Film grain: luminance noise, a few levels in amplitude.
let px = ctx.data!.bindMemory(to: UInt8.self, capacity: W * H * 4)
var rng = SplitMix(seed: 42)
for i in 0..<(W * H) {
    let n = Int((rng.unit() + rng.unit() - 1) * 9)
    for c in 0..<3 { px[i * 4 + c] = UInt8(clamping: Int(px[i * 4 + c]) + n) }
}

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
