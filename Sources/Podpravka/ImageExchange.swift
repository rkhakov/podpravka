import AppKit
import CoreImage
import Vision

enum ImageLoader {
    static func image(data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(image(source:))
    }

    static func image(url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(image(source:))
    }

    /// Decodes the first frame at full size with its EXIF orientation applied.
    private static func image(source: CGImageSource) -> CGImage? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

enum Clipboard {
    static var hasImage: Bool { NSImage.canInit(with: .general) }

    static func image(from pasteboard: NSPasteboard = .general) -> CGImage? {
        let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        if let url = fileURLs?.first, let image = ImageLoader.image(url: url) { return image }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), let image = ImageLoader.image(data: data) { return image }
        }
        return NSImage(pasteboard: pasteboard)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    static func write(_ image: CGImage) {
        let rep = NSBitmapImageRep(cgImage: image)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let png = rep.representation(using: .png, properties: [:]) { pasteboard.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }
}

enum BackgroundRemover {
    /// The image with everything but the foreground subjects made transparent,
    /// or nil when Vision finds no subject.
    static func removeBackground(from image: CGImage) throws -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let observation = request.results?.first else { return nil }
        let buffer = try observation.generateMaskedImage(
            ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: false
        )
        let masked = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(masked, from: masked.extent, format: .RGBA8, colorSpace: Bitmap.colorSpace)
    }
}
