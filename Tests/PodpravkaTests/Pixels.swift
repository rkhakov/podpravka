import CoreGraphics
import Foundation

/// A premultiplied 8-bit sRGB pixel, the format Podpravka keeps its layers in.
struct RGBA: Equatable, CustomStringConvertible {
    var r, g, b, a: UInt8

    init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) {
        (self.r, self.g, self.b, self.a) = (r, g, b, a)
    }

    static let clear = RGBA(0, 0, 0, 0)
    static let white = RGBA(255, 255, 255)
    static let black = RGBA(0, 0, 0)
    static let red = RGBA(255, 0, 0)
    static let green = RGBA(0, 255, 0)
    static let blue = RGBA(0, 0, 255)
    /// Red at half opacity over white.
    static let pink = RGBA(255, 128, 128)

    var description: String { "(\(r) \(g) \(b) \(a))" }

    var cgColor: CGColor {
        guard a > 0 else { return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0) }
        let alpha = CGFloat(a)
        return CGColor(srgbRed: CGFloat(r) / alpha, green: CGFloat(g) / alpha, blue: CGFloat(b) / alpha, alpha: alpha / 255)
    }
}

private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
private let premultipliedRGBA = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

/// An image from rows of pixels, top row first.
func makeImage(_ rows: [[RGBA]]) -> CGImage {
    let width = rows[0].count, height = rows.count
    let bytes = rows.flatMap { $0.flatMap { [$0.r, $0.g, $0.b, $0.a] } }
    return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: sRGB, bitmapInfo: premultipliedRGBA, provider: CGDataProvider(data: Data(bytes) as CFData)!,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
}

/// The image's pixels as rows, top row first.
func pixels(_ image: CGImage) -> [[RGBA]] {
    let width = image.width, height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
        let ctx = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: sRGB, bitmapInfo: premultipliedRGBA.rawValue
        )!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return (0..<height).map { y in
        (0..<width).map { x in
            let i = (y * width + x) * 4
            return RGBA(bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3])
        }
    }
}

/// Equal within one step per channel, the rounding that blending may add.
func isClose(_ a: [[RGBA]], _ b: [[RGBA]]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { rowA, rowB in
        rowA.count == rowB.count && zip(rowA, rowB).allSatisfy { p, q in
            [(p.r, q.r), (p.g, q.g), (p.b, q.b), (p.a, q.a)].allSatisfy { abs(Int($0) - Int($1)) <= 1 }
        }
    }
}
