// Runs Vision foreground-instance cutout on assets/scene.png exactly as the app does.
// Writes assets/scene-cutout.png and assets/scene-cutout-preview.png (cutout over a checkerboard).
import AppKit
import CoreImage
import Vision

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets"
let image = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: "\(dir)/scene.png")))!.cgImage!

let request = VNGenerateForegroundInstanceMaskRequest()
let handler = VNImageRequestHandler(cgImage: image)
try handler.perform([request])
guard let observation = request.results?.first else { print("FAIL: no subject found"); exit(1) }
print("instances: \(observation.allInstances.count)")
let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: false)

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
let ci = CIContext()
let cutout = ci.createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(x: 0, y: 0, width: image.width, height: image.height), format: .RGBA8, colorSpace: srgb)!
func save(_ img: CGImage, _ name: String) throws {
    try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
}
try save(cutout, "scene-cutout.png")

// Alpha statistics: bounding box and how many pixels are partially transparent.
let w = cutout.width, h = cutout.height
let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(cutout, in: CGRect(x: 0, y: 0, width: w, height: h))
let px = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
var minX = w, minY = h, maxX = 0, maxY = 0, opaque = 0, partial = 0
for y in 0..<h { for x in 0..<w {
    let a = px[(y * w + x) * 4 + 3]
    if a > 250 { opaque += 1 } else if a > 5 { partial += 1 }
    if a > 128 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
}}
print("bbox (top-left origin): x \(minX)...\(maxX), y \(minY)...\(maxY); opaque px \(opaque), partial px \(partial)")

// Preview over a checkerboard.
let pv = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb,
                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
for ty in 0..<(h / 20 + 1) { for tx in 0..<(w / 20 + 1) {
    pv.setFillColor((tx + ty) % 2 == 0 ? CGColor(gray: 0.85, alpha: 1) : CGColor(gray: 1, alpha: 1))
    pv.fill(CGRect(x: tx * 20, y: ty * 20, width: 20, height: 20))
}}
pv.draw(cutout, in: CGRect(x: 0, y: 0, width: w, height: h))
try save(pv.makeImage()!, "scene-cutout-preview.png")
print("ok")
