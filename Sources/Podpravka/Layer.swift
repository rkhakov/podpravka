import AppKit

final class Layer: Identifiable {
    struct State {
        let id: UUID
        let name: String
        let isVisible: Bool
        let opacity: CGFloat
        let image: CGImage
    }

    let id: UUID
    var name: String
    var isVisible: Bool
    var opacity: CGFloat
    /// Never write into its pixel data directly: images made from it share the buffer
    /// copy-on-write, and only drawing through Core Graphics triggers the copy.
    private(set) var context: CGContext
    private var thumbnailCache: (revision: Int, image: CGImage)?

    init(id: UUID = UUID(), name: String, size: CGSize, isVisible: Bool = true, opacity: CGFloat = 1) {
        self.id = id
        self.name = name
        self.isVisible = isVisible
        self.opacity = opacity
        context = Bitmap.context(size)
    }

    convenience init(name: String, image: CGImage) {
        self.init(name: name, size: image.size)
        context.drawUpright(image, in: bounds)
    }

    convenience init(name: String, size: CGSize, fill: CGColor) {
        self.init(name: name, size: size)
        context.setFillColor(fill)
        context.fill(bounds)
    }

    convenience init(state: State) {
        self.init(id: state.id, name: state.name, size: state.image.size, isVisible: state.isVisible, opacity: state.opacity)
        context.drawUpright(state.image, in: bounds)
    }

    var state: State { State(id: id, name: name, isVisible: isVisible, opacity: opacity, image: image) }
    var size: CGSize { CGSize(width: context.width, height: context.height) }
    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    var image: CGImage { context.makeImage()! }

    func thumbnail(revision: Int) -> CGImage {
        if let cache = thumbnailCache, cache.revision == revision { return cache.image }
        let scale = min(1, 96 / max(size.width, size.height))
        let thumbSize = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let ctx = Bitmap.context(thumbSize)
        ctx.interpolationQuality = .medium
        ctx.drawUpright(image, in: CGRect(origin: .zero, size: thumbSize))
        let thumbnail = ctx.makeImage()!
        thumbnailCache = (revision, thumbnail)
        return thumbnail
    }

    // MARK: Editing

    func draw(_ image: CGImage, in rect: CGRect, alpha: CGFloat = 1, blend: CGBlendMode = .normal) {
        context.saveGState()
        context.setAlpha(alpha)
        context.setBlendMode(blend)
        context.interpolationQuality = image.size == rect.size ? .none : .high
        context.drawUpright(image, in: rect)
        context.restoreGState()
    }

    func erase(_ region: Region) {
        region.erase(in: context)
    }

    func replace(with image: CGImage) {
        let ctx = Bitmap.context(size)
        ctx.drawUpright(image, in: bounds)
        context = ctx
    }

    /// Redraws the layer into a new size through `transform` (in y-down coordinates).
    func redraw(size newSize: CGSize, transform: CGAffineTransform, quality: CGInterpolationQuality) {
        let old = image
        let oldBounds = bounds
        let ctx = Bitmap.context(newSize)
        ctx.saveGState()
        ctx.interpolationQuality = quality
        ctx.concatenate(transform)
        ctx.drawUpright(old, in: oldBounds)
        ctx.restoreGState()
        context = ctx
    }

    func drawText(_ text: NSAttributedString, at origin: CGPoint) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        text.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Scanline flood fill. `tolerance` is the largest per-channel difference (0…255)
    /// from the clicked pixel that still counts as the same color.
    func floodFill(x: Int, y: Int, color: CGColor, tolerance: Int) {
        let ctx = Bitmap.context(size)
        ctx.drawUpright(image, in: bounds)
        let w = ctx.width, h = ctx.height, stride = ctx.bytesPerRow / 4
        let px = ctx.data!.bindMemory(to: UInt32.self, capacity: stride * h)
        let fill = Bitmap.pixel(color)
        let target = px[y * stride + x]
        if target == fill { return }

        func matches(_ v: UInt32) -> Bool {
            var shift: UInt32 = 0
            while shift < 32 {
                if abs(Int((v >> shift) & 0xFF) - Int((target >> shift) & 0xFF)) > tolerance { return false }
                shift += 8
            }
            return true
        }

        var visited = [Bool](repeating: false, count: w * h)
        var stack = [(x, y)]
        while let (sx, sy) = stack.popLast() {
            let row = sy * w, prow = sy * stride
            if visited[row + sx] { continue }
            var x1 = sx, x2 = sx
            while x1 > 0, !visited[row + x1 - 1], matches(px[prow + x1 - 1]) { x1 -= 1 }
            while x2 < w - 1, !visited[row + x2 + 1], matches(px[prow + x2 + 1]) { x2 += 1 }
            for x in x1...x2 {
                px[prow + x] = fill
                visited[row + x] = true
            }
            for ny in [sy - 1, sy + 1] where ny >= 0 && ny < h {
                var inRun = false
                for x in x1...x2 {
                    let open = !visited[ny * w + x] && matches(px[ny * stride + x])
                    if open && !inRun { stack.append((x, ny)) }
                    inRun = open
                }
            }
        }
        context = ctx
    }
}
