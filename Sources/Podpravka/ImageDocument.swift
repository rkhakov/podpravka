import SwiftUI
import UniformTypeIdentifiers

/// A selected part of the canvas: a rectangle, or a free-form outline within one.
struct Region: Equatable {
    var rect: CGRect
    var path: CGPath?

    func contains(_ point: CGPoint) -> Bool {
        path?.contains(point) ?? rect.contains(point)
    }

    /// Makes the region transparent in a y-down context.
    func erase(in ctx: CGContext) {
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        ctx.addPath(path ?? CGPath(rect: rect, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// The region's pixels from a full-canvas image, transparent outside a free-form outline.
    func cut(from image: CGImage) -> CGImage? {
        guard let cropped = image.cropping(to: rect) else { return nil }
        guard let path else { return cropped }
        let ctx = Bitmap.context(rect.size)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        ctx.addPath(path)
        ctx.clip()
        ctx.drawUpright(cropped, in: rect)
        return ctx.makeImage()
    }
}

/// Pixels lifted off the active layer (or pasted) that float above it until committed.
/// `rect` may differ in size from `image`: the pixels are scaled to fit it.
struct Floating {
    var image: CGImage
    var rect: CGRect
    /// Where the pixels were lifted from; nil when they were pasted.
    var source: Region?
    /// Moved, resized or turned since it was lifted; pasted pixels always count as changed.
    var isModified = false

    var isUnchanged: Bool { source != nil && !isModified }

    /// The pixels at their current size.
    var rendered: CGImage { image.size == rect.size ? image : image.scaled(to: rect.size) }
}

enum Selection {
    case none
    case area(Region)
    case floating(Floating)

    var rect: CGRect? {
        switch self {
        case .none: nil
        case .area(let region): region.rect
        case .floating(let floating): floating.rect
        }
    }

    func contains(_ point: CGPoint) -> Bool {
        switch self {
        case .none: false
        case .area(let region): region.contains(point)
        case .floating(let floating): floating.rect.contains(point)
        }
    }

    var floating: Floating? {
        if case .floating(let floating) = self { floating } else { nil }
    }
}

final class ImageDocument: ReferenceFileDocument {
    static let writableContentTypes: [UTType] = [.png, .jpeg, .heic, .tiff, .bmp]
    /// New documents take the first type, so it must be a writable one.
    static let readableContentTypes: [UTType] = writableContentTypes + [.image]

    /// A stroke or shape in progress, drawn above the active layer.
    struct Overlay {
        let image: CGImage
        let alpha: CGFloat
        let blend: CGBlendMode
    }

    struct State {
        let size: CGSize
        let layers: [Layer.State]
        let activeLayerID: UUID
        let selection: Selection
    }

    @Published private(set) var size: CGSize
    @Published private(set) var layers: [Layer]
    @Published private(set) var activeLayerID: UUID
    @Published var selection = Selection.none
    /// Bumped on every undoable change; used to refresh layer thumbnails.
    @Published private(set) var revision = 0
    /// A new blank document that nothing was done to yet: pasting replaces it.
    private(set) var isPristine: Bool
    weak var undoManager: UndoManager?

    init(image: CGImage? = nil) {
        let layer = image.map { Layer(name: String(localized: "Фон"), image: $0) }
            ?? Layer(name: String(localized: "Фон"), size: CGSize(width: 1280, height: 800), fill: .white)
        size = layer.size
        layers = [layer]
        activeLayerID = layer.id
        isPristine = image == nil
    }

    convenience init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let image = ImageLoader.image(data: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.init(image: image)
    }

    func snapshot(contentType: UTType) throws -> CGImage {
        flattened()
    }

    func fileWrapper(snapshot: CGImage, configuration: WriteConfiguration) throws -> FileWrapper {
        let type = configuration.contentType
        let image = type.conforms(to: .jpeg) || type.conforms(to: .bmp) ? snapshot.onWhite() : snapshot
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return FileWrapper(regularFileWithContents: data as Data)
    }

    // MARK: State and undo

    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    var activeIndex: Int { layers.firstIndex { $0.id == activeLayerID } ?? layers.count - 1 }
    var activeLayer: Layer { layers[activeIndex] }

    var state: State {
        State(size: size, layers: layers.map(\.state), activeLayerID: activeLayerID, selection: selection)
    }

    /// Runs `change` as one undoable step.
    func edit(_ name: String, _ change: () -> Void) {
        let before = state
        change()
        finish(name, from: before)
    }

    /// Registers the change since `before` as one undoable step.
    func finish(_ name: String, from before: State) {
        isPristine = false
        registerUndo(name, restoring: before)
        revision += 1
    }

    private func registerUndo(_ name: String, restoring state: State) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { document in
            let current = document.state
            document.size = state.size
            document.layers = state.layers.map(Layer.init(state:))
            document.activeLayerID = state.activeLayerID
            document.selection = state.selection
            document.registerUndo(name, restoring: current)
            document.revision += 1
        }
        undoManager.setActionName(name)
    }

    // MARK: Rendering

    /// Composites the visible layers into a y-down context in document coordinates.
    func render(in ctx: CGContext, overlay: Overlay? = nil) {
        let floating = selection.floating
        for layer in layers where layer.isVisible {
            let decorated = layer.id == activeLayerID && (overlay != nil || floating != nil)
            ctx.saveGState()
            ctx.setAlpha(layer.opacity)
            if decorated {
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                ctx.setAlpha(1)
            }
            ctx.drawUpright(layer.image, in: bounds)
            if decorated {
                floating?.source?.erase(in: ctx)
                if let overlay {
                    ctx.setAlpha(overlay.alpha)
                    ctx.setBlendMode(overlay.blend)
                    ctx.drawUpright(overlay.image, in: bounds)
                    ctx.setAlpha(1)
                    ctx.setBlendMode(.normal)
                }
                if let floating {
                    ctx.interpolationQuality = floating.image.size == floating.rect.size ? .none : .medium
                    ctx.drawUpright(floating.image, in: floating.rect)
                }
                ctx.endTransparencyLayer()
            }
            ctx.restoreGState()
        }
    }

    func flattened() -> CGImage {
        let ctx = Bitmap.context(size)
        render(in: ctx)
        return ctx.makeImage()!
    }

    /// The visible color of the pixel under `point`.
    func color(at point: CGPoint) -> CGColor? {
        guard bounds.contains(point) else { return nil }
        let ctx = Bitmap.context(width: 1, height: 1)
        ctx.translateBy(x: -point.x.rounded(.down), y: -point.y.rounded(.down))
        render(in: ctx)
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let alpha = CGFloat(px[3]) / 255
        guard alpha > 0 else { return CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0) }
        func channel(_ i: Int) -> CGFloat { min(1, CGFloat(px[i]) / 255 / alpha) }
        return CGColor(srgbRed: channel(0), green: channel(1), blue: channel(2), alpha: alpha)
    }

    // MARK: Painting

    func paint(_ overlay: Overlay, in rect: CGRect, name: String) {
        edit(name) { activeLayer.draw(overlay.image, in: rect, alpha: overlay.alpha, blend: overlay.blend) }
    }

    func drawText(_ text: NSAttributedString, at origin: CGPoint) {
        edit(String(localized: "Текст")) { activeLayer.drawText(text, at: origin) }
    }

    func fill(at point: CGPoint, color: CGColor, tolerance: Double) {
        guard bounds.contains(point) else { return }
        edit(String(localized: "Заливка")) {
            commitFloating()
            activeLayer.floodFill(x: Int(point.x), y: Int(point.y), color: color, tolerance: Int(tolerance * 255))
        }
    }

    func replaceLayer(_ id: UUID, with image: CGImage, name: String) {
        guard let layer = layers.first(where: { $0.id == id }), layer.size == image.size else { return }
        edit(name) { layer.replace(with: image) }
    }

    // MARK: Selection

    func selectAll() {
        deselect()
        selection = .area(Region(rect: bounds))
    }

    /// Commits floating pixels and drops the selection.
    func deselect() {
        switch selection {
        case .none:
            return
        case .area:
            selection = .none
        case .floating(let floating):
            if floating.isUnchanged {
                selection = .none
            } else {
                edit(floating.source == nil ? String(localized: "Вставить") : String(localized: "Переместить")) { commitFloating() }
            }
        }
    }

    /// Turns a selected area into floating pixels so they can be moved.
    func liftSelection() {
        guard case .area(let region) = selection, let image = region.cut(from: activeLayer.image) else { return }
        selection = .floating(Floating(image: image, rect: region.rect, source: region))
    }

    func moveSelection(by offset: CGVector) {
        liftSelection()
        guard case .floating(var floating) = selection else { return }
        floating.rect = floating.rect.offsetBy(dx: offset.dx, dy: offset.dy)
        floating.isModified = true
        selection = .floating(floating)
    }

    /// Stretches the selected pixels to `rect`.
    func resizeSelection(to rect: CGRect) {
        liftSelection()
        guard case .floating(var floating) = selection, rect.width >= 1, rect.height >= 1 else { return }
        floating.rect = rect
        floating.isModified = true
        selection = .floating(floating)
    }

    func deleteSelection() {
        switch selection {
        case .none:
            return
        case .area(let region):
            edit(String(localized: "Удалить")) { activeLayer.erase(region) }
        case .floating(let floating):
            edit(String(localized: "Удалить")) {
                if let source = floating.source { activeLayer.erase(source) }
                selection = .none
            }
        }
    }

    /// Pastes as floating pixels at `origin`, growing the canvas if the image is larger.
    /// A pristine document takes the image's size and contents instead.
    func paste(_ image: CGImage, at origin: CGPoint) {
        if isPristine {
            edit(String(localized: "Вставить")) {
                let layer = Layer(name: String(localized: "Фон"), image: image)
                size = layer.size
                layers = [layer]
                activeLayerID = layer.id
                selection = .none
            }
            return
        }
        edit(String(localized: "Вставить")) {
            commitFloating()
            let imageSize = image.size
            if imageSize.width > size.width || imageSize.height > size.height {
                let grown = CGSize(width: max(imageSize.width, size.width), height: max(imageSize.height, size.height))
                transformLayers(to: grown, .identity)
            }
            let x = min(max(0, origin.x.rounded()), size.width - imageSize.width)
            let y = min(max(0, origin.y.rounded()), size.height - imageSize.height)
            selection = .floating(Floating(image: image, rect: CGRect(origin: CGPoint(x: x, y: y), size: imageSize), source: nil))
        }
    }

    private func commitFloating() {
        guard case .floating(let floating) = selection else { return }
        if let source = floating.source { activeLayer.erase(source) }
        activeLayer.draw(floating.image, in: floating.rect)
        selection = .none
    }

    // MARK: Image

    func cropToSelection() {
        guard let rect = selection.rect?.intersection(bounds).integral, !rect.isEmpty else { return }
        edit(String(localized: "Обрезать")) {
            commitFloating()
            selection = .none
            transformLayers(to: rect.size, CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        }
    }

    /// Rotates or flips the selection if there is one, otherwise the whole image.
    func orient(_ orientation: Orientation) {
        if selection.rect != nil {
            liftSelection()
            guard case .floating(let floating) = selection else { return }
            let image = floating.rendered.oriented(orientation)
            // Round the shift, not the position, so that turning back undoes it exactly.
            let rect = CGRect(
                x: floating.rect.minX + ((floating.rect.width - image.size.width) / 2).rounded(.towardZero),
                y: floating.rect.minY + ((floating.rect.height - image.size.height) / 2).rounded(.towardZero),
                width: image.size.width, height: image.size.height
            )
            edit(orientation.title) { selection = .floating(Floating(image: image, rect: rect, source: floating.source, isModified: true)) }
            return
        }
        edit(orientation.title) {
            transformLayers(to: orientation.size(for: size), orientation.transform(for: size))
        }
    }

    func resize(to newSize: CGSize) {
        guard newSize != size else { return }
        let scale = CGAffineTransform(scaleX: newSize.width / size.width, y: newSize.height / size.height)
        edit(String(localized: "Изменение размера")) {
            commitFloating()
            transformLayers(to: newSize, scale, quality: .high)
        }
    }

    /// Changes the canvas size without scaling; `anchor` says which part of the picture stays put.
    func resizeCanvas(to newSize: CGSize, anchor: UnitPoint) {
        guard newSize != size else { return }
        let dx = ((newSize.width - size.width) * anchor.x).rounded()
        let dy = ((newSize.height - size.height) * anchor.y).rounded()
        edit(String(localized: "Размер холста")) {
            commitFloating()
            transformLayers(to: newSize, CGAffineTransform(translationX: dx, y: dy))
        }
    }

    private func transformLayers(to newSize: CGSize, _ transform: CGAffineTransform, quality: CGInterpolationQuality = .none) {
        for layer in layers { layer.redraw(size: newSize, transform: transform, quality: quality) }
        size = newSize
        selection = .none
    }

    // MARK: Layers

    func setActiveLayer(_ id: UUID) {
        guard id != activeLayerID else { return }
        deselect()
        activeLayerID = id
    }

    func addLayer() {
        let used = Set(layers.map(\.name))
        let name = (1...).lazy.map { String(localized: "Слой \($0)") }.first { !used.contains($0) }!
        edit(String(localized: "Новый слой")) {
            commitFloating()
            let layer = Layer(name: name, size: size)
            layers.insert(layer, at: activeIndex + 1)
            activeLayerID = layer.id
        }
    }

    func duplicateLayer() {
        edit(String(localized: "Дублировать слой")) {
            commitFloating()
            let source = activeLayer
            let copy = Layer(name: String(localized: "\(source.name) копия"), image: source.image)
            copy.opacity = source.opacity
            layers.insert(copy, at: activeIndex + 1)
            activeLayerID = copy.id
        }
    }

    func deleteLayer() {
        guard layers.count > 1 else { return }
        edit(String(localized: "Удалить слой")) {
            selection = .none
            let index = activeIndex
            layers.remove(at: index)
            activeLayerID = layers[max(0, index - 1)].id
        }
    }

    func moveActiveLayer(up: Bool) {
        let index = activeIndex, target = up ? index + 1 : index - 1
        guard layers.indices.contains(target) else { return }
        edit(String(localized: "Порядок слоёв")) {
            commitFloating()
            layers.swapAt(index, target)
        }
    }

    func mergeDown() {
        let index = activeIndex
        guard index > 0 else { return }
        edit(String(localized: "Объединить слои")) {
            commitFloating()
            let top = layers[index], below = layers[index - 1]
            if top.isVisible {
                // Move the lower layer's opacity into its pixels, so it doesn't fade the top layer too.
                below.draw(below.image, in: bounds, alpha: below.opacity, blend: .copy)
                below.opacity = 1
                below.draw(top.image, in: bounds, alpha: top.opacity)
            }
            layers.remove(at: index)
            activeLayerID = below.id
        }
    }

    func flatten() {
        guard layers.count > 1 else { return }
        edit(String(localized: "Свести слои")) {
            let layer = Layer(name: String(localized: "Фон"), image: flattened())
            layers = [layer]
            activeLayerID = layer.id
            selection = .none
        }
    }

    func setVisible(_ layer: Layer, _ visible: Bool) {
        edit(visible ? String(localized: "Показать слой") : String(localized: "Скрыть слой")) { layer.isVisible = visible }
    }

    /// Changes opacity without an undo step; pair with `state` and `finish` around a drag.
    func setActiveOpacity(_ opacity: CGFloat) {
        objectWillChange.send()
        activeLayer.opacity = opacity
    }
}
