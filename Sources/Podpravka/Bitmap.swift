import AppKit

/// All pixel buffers are 8-bit premultiplied RGBA in sRGB, with a y-down coordinate
/// system so that (0, 0) is the top-left pixel, matching the canvas view and CGImage cropping.
enum Bitmap {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func context(_ size: CGSize) -> CGContext {
        context(width: Int(size.width), height: Int(size.height))
    }

    static func context(width: Int, height: Int) -> CGContext {
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { fatalError("Cannot allocate a \(width)×\(height) bitmap") }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        return ctx
    }

    /// The color as a premultiplied RGBA pixel in memory order.
    static func pixel(_ color: CGColor) -> UInt32 {
        let c = color.converted(to: colorSpace, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
        let a = c.count > 3 ? c[3] : 1
        func byte(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return byte(c[0] * a) | byte(c[1] * a) << 8 | byte(c[2] * a) << 16 | byte(a) << 24
    }
}

extension CGContext {
    /// Draws an image right side up in a y-down context.
    func drawUpright(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}

/// A quarter turn or a mirror image, of the whole picture or a selection.
enum Orientation {
    case rotateLeft, rotateRight, flipHorizontal, flipVertical

    var title: String {
        switch self {
        case .rotateLeft: String(localized: "Поворот влево")
        case .rotateRight: String(localized: "Поворот вправо")
        case .flipHorizontal: String(localized: "Отражение по горизонтали")
        case .flipVertical: String(localized: "Отражение по вертикали")
        }
    }

    func size(for size: CGSize) -> CGSize {
        switch self {
        case .rotateLeft, .rotateRight: CGSize(width: size.height, height: size.width)
        case .flipHorizontal, .flipVertical: size
        }
    }

    /// Maps y-down coordinates of a picture of `size` into the turned picture.
    func transform(for size: CGSize) -> CGAffineTransform {
        switch self {
        case .rotateRight: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0)
        case .rotateLeft: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: size.width)
        case .flipHorizontal: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)
        case .flipVertical: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)
        }
    }
}

extension CGImage {
    var size: CGSize { CGSize(width: width, height: height) }

    func scaled(to newSize: CGSize) -> CGImage {
        let ctx = Bitmap.context(newSize)
        ctx.interpolationQuality = .high
        ctx.drawUpright(self, in: CGRect(origin: .zero, size: newSize))
        return ctx.makeImage()!
    }

    /// The smallest rectangle (y-down) holding every pixel that differs from the
    /// bottom-right one, taken as the background; nil when the image is all background.
    func contentBounds() -> CGRect? {
        let ctx = Bitmap.context(size)
        ctx.drawUpright(self, in: CGRect(origin: .zero, size: size))
        let w = ctx.width, h = ctx.height, stride = ctx.bytesPerRow / 4
        let px = ctx.data!.bindMemory(to: UInt32.self, capacity: stride * h)
        let background = px[(h - 1) * stride + w - 1]
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = y * stride
            for x in 0..<w where px[row + x] != background {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    func oriented(_ orientation: Orientation) -> CGImage {
        let ctx = Bitmap.context(orientation.size(for: size))
        ctx.concatenate(orientation.transform(for: size))
        ctx.drawUpright(self, in: CGRect(origin: .zero, size: size))
        return ctx.makeImage()!
    }

    /// The image composited over white, without an alpha channel (for JPEG and BMP).
    func onWhite() -> CGImage {
        let rect = CGRect(origin: .zero, size: size)
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: Bitmap.colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        ctx.setFillColor(.white)
        ctx.fill(rect)
        ctx.draw(self, in: rect)
        return ctx.makeImage()!
    }
}
