// Podpravka promo renderer.
// Build: swiftc -O -swift-version 5 make-video.swift -o make-video
// Run:   ./make-video [render|mux|stills [times…]|probe|all] [ru|en]   (default: all ru)
//        from promo/, after ./scripts/build-app.sh has made build/icon-1024.png.

import AppKit
import AVFoundation
import CoreText

setvbuf(stdout, nil, _IONBF, 0)

let dir = FileManager.default.currentDirectoryPath
let mode = CommandLine.arguments.dropFirst().first ?? "all"
let lang = CommandLine.arguments.dropFirst(2).first(where: { Double($0) == nil }) ?? "ru"
let videoURL = URL(fileURLWithPath: dir + "/build-\(lang).mov")
let musicURL = URL(fileURLWithPath: dir + "/music.wav")
let outURL = URL(fileURLWithPath: dir + "/podpravka-promo-\(lang).mp4")

// MARK: - Per-language text and screenshots

struct Lang {
    let hook: [String]                    // three words, last one in accent
    let tagline: String
    let scenes: [(title: String, sub: String)]
    let montage: String
    let punch: (String, String)
    let platform: String
    let shotDir: String                   // screenshots with the UI in this language
    let layersRect: CGRect                // layer list in 05-select, image px
    let textFocus: CGPoint                // canvas text in 04-text, image px
}

let langs: [String: Lang] = [
    "ru": Lang(
        hook: ["Вставил.", "Поправил.", "Готово."],
        tagline: "Редактор картинок для Mac. Просто и быстро.",
        scenes: [
            ("Вставьте картинку", "⌘V — и можно править"),
            ("Кисти и карандаш", "Рисуйте на отдельном слое"),
            ("Фигуры", "13 штук — двигайте и меняйте после"),
            ("Текст", "Любой шрифт, жирный, курсив"),
            ("Фон — в один клик", "Убирается автоматически"),
            ("Каждый объект — на своём слое", "Меняйте размер, фон не страдает"),
            ("Светлая и тёмная тема", "Выглядит как родное приложение Mac"),
            ("Размер холста", "Потяните за край"),
            ("Прозрачность и форматы", "PNG, JPEG, HEIC"),
        ],
        montage: "Без лишнего.",
        punch: ("Быстрые правки.", "И красиво."),
        platform: "Для macOS",
        shotDir: "shots",
        layersRect: CGRect(x: 1888, y: 898, width: 478, height: 482),
        textFocus: CGPoint(x: 1200, y: 840)),
    "en": Lang(
        hook: ["Paste.", "Tweak.", "Done."],
        tagline: "The simple image editor for Mac.",
        scenes: [
            ("Paste any picture", "⌘V and start editing"),
            ("Brushes & pencil", "Draw on a separate layer"),
            ("Shapes", "13 of them — still editable after drawing"),
            ("Text", "Any font, bold, italic, underline"),
            ("Remove background", "One click. Done."),
            ("Every object on its own layer", "Resize freely, the picture stays intact"),
            ("Light & dark", "Feels right at home on your Mac"),
            ("Resize the canvas", "Just drag the edge"),
            ("Transparency & formats", "PNG, JPEG, HEIC"),
        ],
        montage: "Nothing extra.",
        punch: ("Quick edits.", "Done beautifully."),
        platform: "For macOS",
        shotDir: "shots-en",
        layersRect: CGRect(x: 1892, y: 838, width: 474, height: 482),
        textFocus: CGPoint(x: 1160, y: 840)),
]
guard let L = langs[lang] else { fatalError("unknown language \(lang); use ru or en") }
let W: CGFloat = 1920, H: CGFloat = 1080
let FPS = 30
let totalFrames = 900
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

// MARK: - Math & easing

func clamp01(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
func prog(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { clamp01((t - a) / (b - a)) }
func lerp(_ a: CGFloat, _ b: CGFloat, _ k: CGFloat) -> CGFloat { a + (b - a) * k }
func lerp(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: lerp(a.x, b.x, k), y: lerp(a.y, b.y, k)) }
func outCubic(_ t: CGFloat) -> CGFloat { 1 - pow(1 - t, 3) }
func inCubic(_ t: CGFloat) -> CGFloat { t * t * t }
func inOutCubic(_ t: CGFloat) -> CGFloat { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
func outExpo(_ t: CGFloat) -> CGFloat { t >= 1 ? 1 : 1 - pow(2, -10 * t) }
func inOutExpo(_ t: CGFloat) -> CGFloat {
    if t <= 0 { return 0 }
    if t >= 1 { return 1 }
    return t < 0.5 ? pow(2, 20 * t - 10) / 2 : (2 - pow(2, -20 * t + 10)) / 2
}
func inOutSine(_ t: CGFloat) -> CGFloat { -(cos(.pi * t) - 1) / 2 }
/// Damped spring 0 -> 1 with overshoot; u in seconds since start.
func spring(_ u: CGFloat, damp: CGFloat = 7, freq: CGFloat = 14) -> CGFloat {
    u <= 0 ? 0 : 1 - exp(-damp * u) * cos(freq * u)
}

func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [CGFloat((v >> 16) & 0xFF) / 255, CGFloat((v >> 8) & 0xFF) / 255, CGFloat(v & 0xFF) / 255, a])!
}
let white = hex(0xFFFFFF)
let accent = hex(0xFFC94A)

// MARK: - Images

func bitmap(_ w: Int, _ h: Int) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: bitmapInfo)!
}

func resample(_ img: CGImage, _ w: Int, _ h: Int) -> CGImage {
    let c = bitmap(w, h)
    c.interpolationQuality = .high
    c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return c.makeImage()!
}

func load(_ path: String) -> CGImage {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("cannot load \(path)")
    }
    return resample(img, img.width, img.height)
}

/// Screenshot at three resolutions; picks by effective on-screen scale (screen px per 2400-px image px).
struct Mip {
    let full, half, quarter: CGImage
    init(_ path: String) {
        full = load(path)
        half = resample(full, 1200, 800)
        quarter = resample(half, 600, 400)
    }
    func pick(_ s: CGFloat) -> CGImage { s <= 0.26 ? quarter : s <= 0.52 ? half : full }
}

let shotNames = ["01-open", "01b-open-rocket", "02-brush", "03-shape", "04-text", "05-select", "06-removebg", "07-dark-edit",
                 "08-dark-removebg", "09-dark-canvas"]
var shots: [Mip] = []
var icon: CGImage!

/// Soft drop shadow of a 2400x1600 window, pre-rendered at 1/4 scale with a 60-px margin.
let shadowImg: CGImage = {
    let c = bitmap(720, 520)
    c.setShadow(offset: CGSize(width: -10000, height: -16), blur: 36, color: CGColor(gray: 0, alpha: 0.95))
    c.setFillColor(gray: 0, alpha: 1)
    c.addPath(CGPath(roundedRect: CGRect(x: 60 + 10000, y: 60, width: 600, height: 400), cornerWidth: 12, cornerHeight: 12, transform: nil))
    c.fillPath()
    return c.makeImage()!
}()

// MARK: - Drawing primitives (context is y-down, origin top-left)

func drawImg(_ c: CGContext, _ img: CGImage, _ r: CGRect) {
    c.saveGState()
    c.translateBy(x: r.minX, y: r.maxY)
    c.scaleBy(x: 1, y: -1)
    c.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
    c.restoreGState()
}

func effectiveScale(_ c: CGContext) -> CGFloat { let m = c.ctm; return hypot(m.a, m.b) }

enum Align { case center, left }

func text(_ c: CGContext, _ s: String, size: CGFloat, weight: NSFont.Weight = .heavy, color: CGColor = white,
          x: CGFloat, y: CGFloat, alpha: CGFloat = 1, scale: CGFloat = 1, kern: CGFloat = 0,
          align: Align = .center, shadow: CGFloat = 0.5) {
    guard alpha > 0.002, scale > 0.001 else { return }
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attr = NSAttributedString(string: s, attributes: [
        .font: font, .kern: kern,
        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
    ])
    let line = CTLineCreateWithAttributedString(attr)
    let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    let fit = min(1, (W - 200) / w)   // never let a line run wider than the frame minus margins
    c.saveGState()
    c.translateBy(x: x, y: y)
    c.scaleBy(x: scale * fit, y: scale * fit)
    c.setAlpha(alpha)
    if shadow > 0 { c.setShadow(offset: CGSize(width: 0, height: -6), blur: 28, color: CGColor(gray: 0, alpha: shadow)) }
    c.setFillColor(color)
    c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    c.textPosition = CGPoint(x: align == .center ? -w / 2 : 0, y: 0)
    CTLineDraw(line, c)
    c.restoreGState()
}

/// Kinetic "pop": big -> settle with overshoot, plus a fading ghost trail that reads as blur.
func popText(_ c: CGContext, _ s: String, size: CGFloat, color: CGColor = white, x: CGFloat, y: CGFloat,
             u: CGFloat, alpha: CGFloat = 1, extraScale: CGFloat = 1) {
    guard u > 0 else { return }
    let sc = (1 + 0.55 * (1 - spring(u, damp: 9, freq: 16))) * extraScale
    let a = outCubic(prog(u, 0, 0.1)) * alpha
    let ghost = 1 - prog(u, 0, 0.28)
    if ghost > 0 {
        for k in 1...3 {
            text(c, s, size: size, weight: .black, color: color, x: x, y: y, alpha: a * ghost * 0.22,
                 scale: sc * (1 + 0.07 * CGFloat(k) * ghost), shadow: 0)
        }
    }
    text(c, s, size: size, weight: .black, color: color, x: x, y: y, alpha: a, scale: sc)
}

func fill(_ c: CGContext, _ color: CGColor) {
    c.setFillColor(color)
    c.fill(CGRect(x: 0, y: 0, width: W, height: H))
}

func radial(_ c: CGContext, _ p: CGPoint, _ r: CGFloat, _ color: UInt32, _ a: CGFloat) {
    guard a > 0.002 else { return }
    let g = CGGradient(colorsSpace: cs, colors: [hex(color, a), hex(color, a * 0.45), hex(color, 0)] as CFArray, locations: [0, 0.45, 1])!
    c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
}

func background(_ c: CGContext, _ t: CGFloat, bright: CGFloat = 0) {
    let g = CGGradient(colorsSpace: cs, colors: [hex(0x0B0824), hex(0x170C3A), hex(0x24093F)] as CFArray, locations: [0, 0.55, 1])!
    c.drawLinearGradient(g, start: .zero, end: CGPoint(x: W, y: H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let blobs: [(UInt32, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (0x6A3CFF, 380, 300, 760, 0.55, 0.0),
        (0x2E6BFF, 1520, 220, 680, 0.38, 1.7),
        (0xE0479E, 1480, 880, 760, 0.42, 3.1),
        (0xFF7A45, 420, 980, 620, 0.32, 4.4),
        (0x9B4DFF, 960, 560, 520, 0.22, 2.2),
    ]
    for (col, bx, by, r, a, ph) in blobs {
        let p = CGPoint(x: bx + sin(t * 0.35 + ph) * 220, y: by + cos(t * 0.27 + ph * 1.3) * 140)
        radial(c, p, r * (1 + bright * 0.35), col, min(1, a * (1 + bright)))
    }
    radial(c, CGPoint(x: W / 2, y: H / 2), 1000, 0xFFFFFF, bright * 0.35)
    let v = CGGradient(colorsSpace: cs, colors: [hex(0, 0), hex(0, 0.55)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(v, startCenter: CGPoint(x: W / 2, y: H / 2), startRadius: 450,
                         endCenter: CGPoint(x: W / 2, y: H / 2), endRadius: 1250, options: [.drawsAfterEndLocation])
}

/// Draws a 2400x1600 window image centered at `center` with scale `s`; `extra` runs in window space.
func window(_ c: CGContext, _ m: Mip, center: CGPoint, s: CGFloat, rot: CGFloat = 0, alpha: CGFloat = 1,
            shadow: CGFloat = 0.7, extra: ((CGContext) -> Void)? = nil) {
    guard alpha > 0.002 else { return }
    c.saveGState()
    c.translateBy(x: center.x, y: center.y)
    c.rotate(by: rot)
    c.scaleBy(x: s, y: s)
    c.translateBy(x: -1200, y: -800)
    c.setAlpha(alpha)
    if shadow > 0 {
        c.saveGState()
        c.setAlpha(alpha * shadow)
        drawImg(c, shadowImg, CGRect(x: -240, y: -240, width: 2880, height: 2080))
        c.restoreGState()
    }
    drawImg(c, m.pick(effectiveScale(c)), CGRect(x: 0, y: 0, width: 2400, height: 1600))
    extra?(c)
    c.restoreGState()
}

let windowPath = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 2400, height: 1600), cornerWidth: 46, cornerHeight: 46, transform: nil)

/// Reveal `target` over the already-drawn window where x + k*y < d, with a glowing edge.
func wipe(_ c: CGContext, target: Mip, k: CGFloat, d: CGFloat, glow: CGFloat) {
    c.saveGState()
    c.addPath(windowPath)
    c.clip()
    let y0: CGFloat = -100, y1: CGFloat = 1700
    c.move(to: CGPoint(x: -3000, y: y0))
    c.addLine(to: CGPoint(x: d - k * y0, y: y0))
    c.addLine(to: CGPoint(x: d - k * y1, y: y1))
    c.addLine(to: CGPoint(x: -3000, y: y1))
    c.closePath()
    c.saveGState()
    c.clip()
    drawImg(c, target.pick(effectiveScale(c)), CGRect(x: 0, y: 0, width: 2400, height: 1600))
    c.restoreGState()
    if glow > 0 {
        let n = CGPoint(x: 1 / hypot(1, k), y: k / hypot(1, k))
        let p = CGPoint(x: d - k * 800, y: 800)
        let band: CGFloat = 110
        let g = CGGradient(colorsSpace: cs, colors: [hex(0x7FD6FF, 0), hex(0x8FB8FF, 0.55 * glow), hex(0xFFFFFF, glow),
                                                      hex(0xFF8FD8, 0.55 * glow), hex(0xFF8FD8, 0)] as CFArray,
                           locations: [0, 0.42, 0.5, 0.58, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: p.x - n.x * band, y: p.y - n.y * band),
                             end: CGPoint(x: p.x + n.x * band, y: p.y + n.y * band), options: [])
    }
    c.restoreGState()
}

func iconAt(_ c: CGContext, center: CGPoint, size: CGFloat, scale: CGFloat, rot: CGFloat, alpha: CGFloat) {
    guard scale > 0.001, alpha > 0.002 else { return }
    c.saveGState()
    c.translateBy(x: center.x, y: center.y)
    c.rotate(by: rot)
    c.scaleBy(x: scale, y: scale)
    c.setAlpha(alpha)
    radial(c, .zero, size * 0.95, 0xFF5FA0, 0.45)
    c.setShadow(offset: CGSize(width: 0, height: -18), blur: 50, color: CGColor(gray: 0, alpha: 0.5))
    drawImg(c, icon, CGRect(x: -size / 2, y: -size / 2, width: size, height: size))
    c.restoreGState()
}

func ring(_ c: CGContext, center: CGPoint, u: CGFloat) {
    let p = prog(u, 0, 0.9)
    guard p > 0, p < 1 else { return }
    let r = 120 + 1000 * outExpo(p)
    c.saveGState()
    c.setStrokeColor(hex(0xFFFFFF, 0.55 * (1 - p)))
    c.setLineWidth(10 * (1 - p) + 1)
    c.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
    c.restoreGState()
}

func flash(_ c: CGContext, _ u: CGFloat, dur: CGFloat = 0.5, peak: CGFloat = 0.9) {
    guard u >= 0 else { return }
    let a = pow(1 - prog(u, 0, dur), 2) * peak
    if a > 0.002 { fill(c, hex(0xFFFFFF, a)) }
}

// MARK: - 0–4 s: hook

func hook(_ c: CGContext, _ t: CGFloat) {
    let bright = inCubic(prog(t, 2.9, 4.0)) * 1.2
    background(c, t, bright: bright)

    // ⌘V keycap: 0.0–0.6
    if t < 0.5 {
        let press = sin(.pi * prog(t, 0.22, 0.36)) * 0.12
        let out = inCubic(prog(t, 0.36, 0.5))
        let sc = (0.55 + 0.45 * spring(t + 0.06, damp: 8, freq: 15)) * (1 - press) * (1 + 1.6 * out)
        let a = 1 - out
        c.saveGState()
        c.translateBy(x: W / 2, y: H / 2)
        c.scaleBy(x: sc, y: sc)
        c.setAlpha(a)
        let r = CGRect(x: -130, y: -130, width: 260, height: 260)
        let key = CGPath(roundedRect: r, cornerWidth: 54, cornerHeight: 54, transform: nil)
        c.setShadow(offset: CGSize(width: 0, height: -20), blur: 50, color: CGColor(gray: 0, alpha: 0.5))
        c.addPath(key)
        c.setFillColor(hex(0xFFFFFF, 0.14))
        c.fillPath()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.addPath(key)
        c.setStrokeColor(hex(0xFFFFFF, 0.45))
        c.setLineWidth(3)
        c.strokePath()
        c.restoreGState()
        text(c, "⌘V", size: 104, weight: .bold, x: W / 2, y: H / 2 + 36 * sc, alpha: a, scale: sc)
    }

    let words: [(String, CGFloat, CGColor)] = [(L.hook[0], 0.5, white), (L.hook[1], 1.5, white), (L.hook[2], 2.5, accent)]
    for (i, (w, t0, col)) in words.enumerated() {
        let baseline = H / 2 + CGFloat(i - 1) * 200 + 55
        let next: CGFloat = i < 2 ? words[i + 1].1 : 99
        let dim = 1 - 0.55 * outCubic(prog(t, next, next + 0.25))
        let fo = prog(t, 3.0 + 0.1 * CGFloat(i), 3.45 + 0.1 * CGFloat(i))
        popText(c, w, size: 160, color: col, x: W / 2, y: baseline - 120 * inCubic(fo) * CGFloat(1 - i),
                u: t - t0, alpha: dim * (1 - fo), extraScale: 1 + 1.8 * inCubic(fo))
    }
}

// MARK: - 4–6 s: logo

func logo(_ c: CGContext, _ t: CGFloat) {
    let u = t - 4
    background(c, t, bright: 0.9 * (1 - outCubic(prog(u, 0, 1.2))) + 0.1)
    ring(c, center: CGPoint(x: W / 2, y: 410), u: u)
    // zoom-through exit into the first feature scene
    let ex = inCubic(prog(t, 5.7, 6.1))
    c.saveGState()
    c.translateBy(x: W / 2, y: H / 2)
    c.scaleBy(x: 1 + 1.6 * ex, y: 1 + 1.6 * ex)
    c.translateBy(x: -W / 2, y: -H / 2)
    let a = 1 - ex
    let sp = spring(u, damp: 6, freq: 13)
    iconAt(c, center: CGPoint(x: W / 2, y: 400), size: 400, scale: sp * (1 + 0.02 * u), rot: (1 - sp) * -0.5, alpha: a)
    let n = outExpo(prog(u, 0.25, 0.85))
    text(c, "Podpravka", size: 124, weight: .heavy, x: W / 2, y: 765 + 40 * (1 - n), alpha: n * a, kern: lerp(30, 0, n))
    let tg = outExpo(prog(u, 0.5, 1.1))
    text(c, L.tagline, size: 40, weight: .medium, color: hex(0xFFFFFF, 0.78),
         x: W / 2, y: 845 + 30 * (1 - tg), alpha: tg * a)
    c.restoreGState()
    flash(c, u, dur: 0.45, peak: 0.95)
}

// MARK: - 6–24 s: feature scenes

enum Trans { case panLeft, panUp, zoom }
enum Effect { case none, wipe(from: Int, k: CGFloat), grip(CGPoint), highlight([CGRect]) }

struct Scene {
    let shot: Int
    let s0, s1: CGFloat
    let focus: CGPoint   // image px the camera pushes toward
    let rot0, rot1: CGFloat
    let trans: Trans     // how this scene enters
    let effect: Effect
}

// Shot indices follow shotNames. Image px are in the 2400x1600 screenshot.
let scenes: [Scene] = [
    Scene(shot: 0, s0: 0.47, s1: 0.56, focus: CGPoint(x: 930, y: 800), rot0: 0.025, rot1: 0, trans: .zoom, effect: .none),
    Scene(shot: 2, s0: 0.52, s1: 0.82, focus: CGPoint(x: 1120, y: 470), rot0: -0.02, rot1: 0.005, trans: .panLeft, effect: .none),
    Scene(shot: 3, s0: 0.55, s1: 1.05, focus: CGPoint(x: 470, y: 520), rot0: 0.02, rot1: 0, trans: .zoom, effect: .none),
    Scene(shot: 4, s0: 0.52, s1: 0.95, focus: L.textFocus, rot0: -0.015, rot1: 0.01, trans: .panUp, effect: .none),
    Scene(shot: 6, s0: 0.5, s1: 0.6, focus: CGPoint(x: 820, y: 800), rot0: 0, rot1: 0, trans: .zoom, effect: .wipe(from: 1, k: 0)),
    Scene(shot: 5, s0: 0.55, s1: 0.66, focus: CGPoint(x: 1230, y: 760), rot0: 0.012, rot1: 0, trans: .panLeft,
          effect: .highlight([L.layersRect, CGRect(x: 222, y: 326, width: 424, height: 394)])),
    Scene(shot: 7, s0: 0.52, s1: 0.6, focus: CGPoint(x: 1200, y: 800), rot0: -0.01, rot1: 0.01, trans: .zoom, effect: .wipe(from: 5, k: 0.6)),
    Scene(shot: 9, s0: 0.52, s1: 0.85, focus: CGPoint(x: 1450, y: 800), rot0: 0.015, rot1: 0, trans: .panUp, effect: .grip(CGPoint(x: 1753, y: 800))),
    Scene(shot: 8, s0: 0.52, s1: 0.8, focus: CGPoint(x: 900, y: 800), rot0: -0.02, rot1: 0, trans: .panLeft, effect: .none),
]
let sceneStart: CGFloat = 6
let bar: CGFloat = 2
let tPre: CGFloat = 0.15, tPost: CGFloat = 0.3   // transition window around each downbeat

/// Eased transition progress for the boundary at time T.
func transP(_ t: CGFloat, _ T: CGFloat) -> CGFloat { inOutExpo(prog(t, T - tPre, T + tPost)) }

struct Placement { var dx: CGFloat = 0, dy: CGFloat = 0, zoom: CGFloat = 1, alpha: CGFloat = 1 }

func placement(_ trans: Trans, _ p: CGFloat, incoming: Bool) -> Placement {
    switch trans {
    case .panLeft: return Placement(dx: incoming ? (1 - p) * 2200 : -p * 2200)
    case .panUp: return Placement(dy: incoming ? (1 - p) * 1400 : -p * 1400)
    case .zoom:
        return incoming ? Placement(zoom: lerp(0.55, 1, p), alpha: clamp01(p * 1.6))
                        : Placement(zoom: lerp(1, 2.4, p), alpha: 1 - p)
    }
}

func sceneWindow(_ c: CGContext, _ i: Int, _ t: CGFloat) {
    let sc = scenes[i]
    let T = sceneStart + bar * CGFloat(i)
    let u = t - T
    var pl = Placement()
    var prev = Placement()
    if u < tPost + 0.01 {
        pl = placement(sc.trans, transP(t, T), incoming: true)
        prev = placement(sc.trans, transP(t - 1 / 30, T), incoming: true)
    } else if i + 1 < scenes.count, t > T + bar - tPre {
        pl = placement(scenes[i + 1].trans, transP(t, T + bar), incoming: false)
        prev = placement(scenes[i + 1].trans, transP(t - 1 / 30, T + bar), incoming: false)
    }
    let k = inOutSine(prog(u, 0.05, bar + 0.1))
    let s = lerp(sc.s0, sc.s1, k) * pl.zoom
    let center = CGPoint(x: 1200, y: 800)
    let F = lerp(center, sc.focus, k)
    let anchor = CGPoint(x: W / 2, y: 675)
    let pos = CGPoint(x: anchor.x + (center.x - F.x) * s, y: anchor.y + (center.y - F.y) * s)
    let rot = lerp(sc.rot0, sc.rot1, k)

    var base = shots[sc.shot]
    var extra: ((CGContext) -> Void)? = nil
    switch sc.effect {
    case .none: break
    case let .wipe(from, slope):
        base = shots[from]
        let p = inOutCubic(prog(u, 0.35, 1.45))
        let span = 2400 + slope * 1600
        let d = lerp(-160, span + 160, p)
        let glow = p > 0 && p < 1 ? 1.0 : 0.0
        let target = shots[sc.shot]
        extra = { c in wipe(c, target: target, k: slope, d: d, glow: glow) }
    case let .grip(pt):
        extra = { c in
            for j in 0..<2 {
                let ph = (u - 0.4 + CGFloat(j) * 0.25) / 0.5
                guard ph > 0 else { continue }
                let f = ph - floor(ph)
                let r = 18 + 70 * outCubic(f)
                c.setStrokeColor(hex(0x4C8DFF, 0.9 * (1 - f)))
                c.setLineWidth(7)
                c.strokeEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r))
            }
        }
    case let .highlight(rects):
        // glowing outlines that fade in one after another and breathe
        extra = { c in
            for (j, r) in rects.enumerated() {
                let a = outCubic(prog(u, 0.45 + 0.3 * CGFloat(j), 0.8 + 0.3 * CGFloat(j))) * (0.75 + 0.25 * sin(u * 7))
                guard a > 0.002 else { continue }
                c.saveGState()
                c.setShadow(offset: .zero, blur: 40, color: hex(0xFFC94A, a))
                c.addPath(CGPath(roundedRect: r, cornerWidth: 28, cornerHeight: 28, transform: nil))
                c.setStrokeColor(hex(0xFFC94A, a))
                c.setLineWidth(9)
                c.strokePath()
                c.restoreGState()
            }
        }
    }

    // motion-blur feel: ghost copies trailing along the pan
    let vx = pl.dx - prev.dx, vy = pl.dy - prev.dy
    if hypot(vx, vy) > 40 {
        for g in stride(from: 3, through: 1, by: -1) {
            let f = CGFloat(g) / 3
            window(c, base, center: CGPoint(x: pos.x + pl.dx - vx * f, y: pos.y + pl.dy - vy * f), s: s, rot: rot,
                   alpha: pl.alpha * 0.28, shadow: 0, extra: extra)
        }
    }
    window(c, base, center: CGPoint(x: pos.x + pl.dx, y: pos.y + pl.dy), s: s, rot: rot, alpha: pl.alpha, extra: extra)
}

func caption(_ c: CGContext, _ sc: (title: String, sub: String), _ u: CGFloat) {
    let a1 = outExpo(prog(u, 0.12, 0.6))
    let a2 = outExpo(prog(u, 0.24, 0.72))
    let out = 1 - inCubic(prog(u, 1.68, 1.9))
    text(c, sc.title, size: 72, weight: .heavy, x: W / 2, y: 132 + 46 * (1 - a1) - 14 * (1 - out), alpha: a1 * out,
         kern: lerp(8, 0, a1), shadow: 0.7)
    text(c, sc.sub, size: 34, weight: .medium, color: hex(0xFFFFFF, 0.8), x: W / 2, y: 190 + 34 * (1 - a2) - 10 * (1 - out),
         alpha: a2 * out, shadow: 0.7)
}

func features(_ c: CGContext, _ t: CGFloat) {
    background(c, t, bright: 0.1)
    let i = min(scenes.count - 1, Int((t - sceneStart) / bar))
    let T = sceneStart + bar * CGFloat(i)
    // during the lead-in to a downbeat draw the outgoing scene, then the incoming one on top
    if i > 0, t < T + tPost { sceneWindow(c, i - 1, t) }
    sceneWindow(c, i, t)
    if i + 1 < scenes.count, t > T + bar - tPre { sceneWindow(c, i + 1, t) }

    // top scrim keeps captions legible when windows push in under them
    let g = CGGradient(colorsSpace: cs, colors: [hex(0x0D0930, 0.97), hex(0x0D0930, 0.88), hex(0x0D0930, 0)] as CFArray, locations: [0, 0.72, 1])!
    c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 310), options: [])
    caption(c, L.scenes[i], t - T)
    flash(c, t - T, dur: 0.25, peak: i == 4 ? 0.35 : 0.12)
}

// MARK: - 24–28 s: build

// Tight crops; scale stays <= ~1.5 screen px per source px so nothing goes soft.
let cuts: [(Int, CGPoint, CGFloat)] = [
    (0, CGPoint(x: 840, y: 800), 1.4),    // rocket
    (3, CGPoint(x: 860, y: 680), 1.4),    // star with handles
    (2, CGPoint(x: 1010, y: 680), 1.4),   // brush trail
    (6, CGPoint(x: 840, y: 800), 1.4),    // cut-out rocket
]

func build(_ c: CGContext, _ t: CGFloat) {
    if t < 26 {
        background(c, t)
        let k = min(3, Int((t - 24) / 0.5))
        let u = t - 24 - 0.5 * CGFloat(k)
        let (shot, f, s0) = cuts[k]
        let s = s0 * (1 + 0.06 * outCubic(u / 0.5))
        let pos = CGPoint(x: W / 2 + (1200 - f.x) * s, y: H / 2 + (800 - f.y) * s)
        window(c, shots[shot], center: pos, s: s, rot: (k % 2 == 0 ? 1 : -1) * 0.03 * (1 - outCubic(u / 0.5)), shadow: 0)
        fill(c, hex(0x0B0824, 0.38))
        flash(c, u, dur: 0.18, peak: 0.3)
        popText(c, L.montage, size: 170, x: W / 2, y: H / 2 + 60, u: t - 24)
    } else {
        let u = t - 26
        let build = inCubic(prog(t, 27.4, 28.0))
        background(c, t, bright: build)
        c.saveGState()
        c.translateBy(x: W / 2, y: H / 2)
        c.rotate(by: -0.17)
        let g = lerp(1.6, 1.0, outExpo(prog(u, 0, 0.8))) * (1 + 0.04 * u) * (1 + 0.6 * build)
        c.scaleBy(x: g, y: g)
        for row in -2...2 {
            let off = CGFloat(row % 2 == 0 ? 1 : -1) * (u * 90 + 120)
            for col in -3...3 {
                let idx = ((row + 2) * 4 + col + 3) % shots.count
                let p = CGPoint(x: CGFloat(col) * 530 + off, y: CGFloat(row) * 370)
                window(c, shots[idx], center: p, s: 0.2, shadow: 0.5)
            }
        }
        c.restoreGState()
        fill(c, hex(0x0B0824, 0.55 * (1 - build * 0.5)))
        let ex = inCubic(prog(t, 27.55, 28.0))
        popText(c, L.punch.0, size: 150, x: W / 2, y: H / 2 - 30, u: u, alpha: 1 - ex, extraScale: 1 + 1.5 * ex)
        popText(c, L.punch.1, size: 150, color: accent, x: W / 2, y: H / 2 + 150, u: u - 1, alpha: 1 - ex,
                extraScale: 1 + 1.5 * ex)
    }
}

// MARK: - 28–30 s: end card

func endCard(_ c: CGContext, _ t: CGFloat) {
    let u = t - 28
    background(c, t, bright: 0.9 * (1 - outCubic(prog(u, 0, 1.2))) + 0.1)
    ring(c, center: CGPoint(x: W / 2, y: 400), u: u)
    c.saveGState()
    let settle = 1 + 0.025 * u
    c.translateBy(x: W / 2, y: H / 2)
    c.scaleBy(x: settle, y: settle)
    c.translateBy(x: -W / 2, y: -H / 2)
    let sp = spring(u, damp: 6, freq: 13)
    iconAt(c, center: CGPoint(x: W / 2, y: 400), size: 360, scale: sp, rot: (1 - sp) * 0.5, alpha: 1)
    let n = outExpo(prog(u, 0.15, 0.75))
    text(c, "Podpravka", size: 120, weight: .heavy, x: W / 2, y: 740 + 40 * (1 - n), alpha: n, kern: lerp(30, 0, n))
    let m = outExpo(prog(u, 0.35, 0.95))
    text(c, L.platform, size: 44, weight: .semibold, color: hex(0xFFFFFF, 0.75), x: W / 2, y: 815 + 30 * (1 - m), alpha: m, kern: 2)
    c.restoreGState()
    flash(c, u, dur: 0.5, peak: 0.95)
    let fade = outCubic(prog(t, 29.65, 29.97))
    if fade > 0 { fill(c, hex(0, fade)) }
}

// MARK: - Frame dispatch

func drawFrame(_ c: CGContext, _ t: CGFloat) {
    switch t {
    case ..<4: hook(c, t)
    case ..<6: logo(c, t)
    case ..<24: features(c, t)
    case ..<28: build(c, t)
    default: endCard(c, t)
    }
}

func render() {
    try? FileManager.default.removeItem(at: videoURL)
    let writer = try! AVAssetWriter(outputURL: videoURL, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: 1920, AVVideoHeightKey: 1080,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 24_000_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalKey: 30,
        ] as [String: Any],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 1920, kCVPixelBufferHeightKey as String: 1080,
    ])
    writer.add(input)
    guard writer.startWriting() else { fatalError("writer: \(String(describing: writer.error))") }
    writer.startSession(atSourceTime: .zero)

    let start = Date()
    var f = 0
    while f < totalFrames {
        let n = min(24, totalFrames - f)
        let bufs: [CVPixelBuffer] = (0..<n).map { _ in
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            return pb!
        }
        let first = f
        DispatchQueue.concurrentPerform(iterations: n) { k in
            let pb = bufs[k]
            CVPixelBufferLockBaseAddress(pb, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: 1920, height: 1080, bitsPerComponent: 8,
                              bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: cs, bitmapInfo: bitmapInfo)!
            c.translateBy(x: 0, y: H)
            c.scaleBy(x: 1, y: -1)
            c.interpolationQuality = .high
            c.setShouldAntialias(true)
            drawFrame(c, CGFloat(first + k) / CGFloat(FPS))
            CVPixelBufferUnlockBaseAddress(pb, [])
        }
        for k in 0..<n {
            while !input.isReadyForMoreMediaData { usleep(2000) }
            adaptor.append(bufs[k], withPresentationTime: CMTime(value: Int64(first + k), timescale: CMTimeScale(FPS)))
        }
        f += n
        print("frames \(f)/\(totalFrames)  \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
    }
    input.markAsFinished()
    let sem = DispatchSemaphore(value: 0)
    writer.finishWriting { sem.signal() }
    sem.wait()
    if writer.status != .completed { fatalError("writer failed: \(String(describing: writer.error))") }
}

func mux() async throws {
    for _ in 0..<30 where !FileManager.default.fileExists(atPath: musicURL.path) {
        print("waiting for music.wav …")
        try await Task.sleep(nanoseconds: 30_000_000_000)
    }
    let v = AVURLAsset(url: videoURL), a = AVURLAsset(url: musicURL)
    let comp = AVMutableComposition()
    let vdur = try await v.load(.duration)
    let adur = try await a.load(.duration)
    guard let vt = try await v.loadTracks(withMediaType: .video).first,
          let at = try await a.loadTracks(withMediaType: .audio).first else { fatalError("missing tracks") }
    let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
    try cv.insertTimeRange(CMTimeRange(start: .zero, duration: vdur), of: vt, at: .zero)
    let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
    try ca.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(vdur, adur)), of: at, at: .zero)
    try? FileManager.default.removeItem(at: outURL)
    let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality)!
    try await ex.export(to: outURL, as: .mp4)
    print("exported \(outURL.path)")
}

func probe() async throws {
    let asset = AVURLAsset(url: outURL)
    let dur = try await asset.load(.duration)
    print("duration: \(String(format: "%.3f", dur.seconds)) s")
    for tr in try await asset.load(.tracks) {
        let (size, fps, fmt) = try await tr.load(.naturalSize, .nominalFrameRate, .formatDescriptions)
        let sub = fmt.first.map { CMFormatDescriptionGetMediaSubType($0) } ?? 0
        let code = String(bytes: withUnsafeBytes(of: sub.bigEndian, Array.init), encoding: .ascii) ?? "?"
        print("track \(tr.mediaType.rawValue) codec=\(code) size=\(Int(size.width))x\(Int(size.height)) fps=\(fps)")
    }
}

func stills(_ times: [Double]) async throws {
    let gen = AVAssetImageGenerator(asset: AVURLAsset(url: outURL))
    gen.requestedTimeToleranceBefore = .zero
    gen.requestedTimeToleranceAfter = .zero
    let fdir = URL(fileURLWithPath: dir + "/frames/\(lang)")
    try FileManager.default.createDirectory(at: fdir, withIntermediateDirectories: true)
        for t in times {
        let (img, _) = try await gen.image(at: CMTime(seconds: t, preferredTimescale: 600))
        let url = fdir.appendingPathComponent(String(format: "t%05.2f.png", t))
        let dst = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, img, nil)
        CGImageDestinationFinalize(dst)
        print(url.path)
    }
}

if mode == "render" || mode == "all" {
    shots = shotNames.map { Mip(dir + "/\(L.shotDir)/\($0).png") }
    icon = load(dir + "/../build/icon-1024.png")
    render()
}
if mode == "mux" || mode == "all" { try await mux(); try FileManager.default.removeItem(at: videoURL) }
if mode == "probe" || mode == "all" { try await probe() }
if mode == "stills" || mode == "all" {
    let extra = CommandLine.arguments.dropFirst(2).compactMap { Double($0) }
    let defaults: [Double] = [0.6, 2.6, 4.5, 7, 9, 15, 17, 19, 21, 25, 27.5, 29]
    try await stills(extra.isEmpty ? defaults : extra)
}
