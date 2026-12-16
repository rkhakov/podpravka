import AppKit
import SwiftUI

/// The canvas inside a magnifying scroll view. One view point is one image pixel.
final class CanvasView: NSView, NSTextViewDelegate, NSMenuItemValidation {
    private enum Gesture {
        case paint(last: CGPoint, color: CGColor)
        case shape(constrains: Bool)
        case shapeMove(last: CGPoint)
        case shapeHandle(Handle, original: CGRect)
        case shapeEndpoint(isStart: Bool)
        case select(start: CGPoint)
        case lasso
        case move(last: CGPoint)
        case resize(Handle, original: CGRect)
    }

    /// A stroke or shape drawn into `scratch` until it is committed to the layer.
    private struct Pass {
        var alpha: CGFloat
        var blend: CGBlendMode
        var name: String
        var dirty = CGRect.null
    }

    /// A shape that can still be moved, resized and recolored, as in Paint,
    /// until the next click outside it.
    private struct PendingShape {
        var kind: ShapeKind
        var start: CGPoint
        var end: CGPoint
        /// Drawn with the right button: outline and fill colors trade places.
        var swapsColors: Bool

        var rect: CGRect {
            CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        }
    }

    /// Grip size on screen, in points, and how close a click must land to grab one.
    private static let handleSize: CGFloat = 9
    private static let handleHitSize: CGFloat = 14

    private static let zoomLevels: [CGFloat] = [0.05, 0.1, 0.25, 1.0 / 3, 0.5, 2.0 / 3, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32]

    private static let checker: CGImage = {
        let ctx = Bitmap.context(width: 2, height: 2)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        ctx.setFillColor(gray: 0.86, alpha: 1)
        ctx.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
        ctx.fill(CGRect(x: 0, y: 1, width: 1, height: 1))
        return ctx.makeImage()!
    }()

    let editor: Editor
    private var document: ImageDocument { editor.document }
    private var gesture: Gesture?
    private var pass: Pass?
    private var scratch: CGContext?
    private var sprayTimer: Timer?
    private var textView: NSTextView?
    private var pendingShape: PendingShape?
    private var lasso: CGMutablePath?
    private var trackingArea: NSTrackingArea?
    private var magnifyObserver: NSObjectProtocol?
    private var didInitialFit = false

    init(editor: Editor) {
        self.editor = editor
        super.init(frame: CGRect(origin: .zero, size: editor.document.size))
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var magnification: CGFloat { enclosingScrollView?.magnification ?? 1 }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, let scrollView = enclosingScrollView else { return }
        if magnifyObserver == nil {
            magnifyObserver = NotificationCenter.default.addObserver(
                forName: NSScrollView.didEndLiveMagnifyNotification, object: scrollView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.magnificationChanged() }
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !didInitialFit else { return }
            didInitialFit = true
            zoomToFit()
            window.makeFirstResponder(self)
        }
    }

    /// Brings the view in line with the document and editor after either changed.
    func refresh() {
        if frame.size != document.size { setFrameSize(document.size) }
        if let textView { applyTextStyle(to: textView) }
        if pendingShape != nil { renderPendingShape() }
        needsDisplay = true
        superview?.needsDisplay = true
        window?.invalidateCursorRects(for: self)
        if let superview { window?.invalidateCursorRects(for: superview) }
    }

    // MARK: Zoom

    func zoom(in zoomIn: Bool) {
        let current = magnification
        let next = zoomIn
            ? Self.zoomLevels.first { $0 > current * 1.01 }
            : Self.zoomLevels.last { $0 < current * 0.99 }
        if let next { zoom(to: next) }
    }

    func zoom(to level: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        scrollView.setMagnification(level, centeredAt: CGPoint(x: visibleRect.midX, y: visibleRect.midY))
        magnificationChanged()
    }

    /// Shows the whole image, never enlarging it past 100%.
    func zoomToFit() {
        guard let scrollView = enclosingScrollView else { return }
        refresh()
        let available = scrollView.contentView.frame.size
        guard available.width > 0, available.height > 0 else { return }
        // Leave room for the floating tool palette and zoom bar.
        let fit = min(1, (available.width - 190) / bounds.width, (available.height - 150) / bounds.height)
        scrollView.magnification = max(fit, scrollView.minMagnification)
        magnificationChanged()
    }

    private func magnificationChanged() {
        editor.zoom = magnification
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = magnification
        let area = dirtyRect.intersection(bounds)

        ctx.saveGState()
        ctx.clip(to: area)
        ctx.interpolationQuality = .none
        let tile = 16 / scale
        ctx.draw(Self.checker, in: CGRect(x: 0, y: 0, width: tile, height: tile), byTiling: true)
        ctx.restoreGState()

        ctx.interpolationQuality = scale >= 1 ? .none : .medium
        let overlay = pass.flatMap { pass in
            scratch?.makeImage().map { ImageDocument.Overlay(image: $0, alpha: pass.alpha, blend: pass.blend) }
        }
        document.render(in: ctx, overlay: overlay)

        if editor.showsPixelGrid, scale >= 8 { drawPixelGrid(ctx, in: area, scale: scale) }

        if let lasso {
            drawMarquee(ctx, lasso, scale: scale)
        } else {
            switch document.selection {
            case .none: break
            case .area(let region): drawMarquee(ctx, region.path ?? CGPath(rect: region.rect, transform: nil), scale: scale)
            case .floating(let floating): drawMarquee(ctx, CGPath(rect: floating.rect, transform: nil), scale: scale)
            }
            if editor.tool == .select, let rect = document.selection.rect, gesture == nil || isResizing {
                drawHandles(ctx, Handle.allCases.map { $0.point(in: rect) }, scale: scale)
            }
        }
        if let shape = pendingShape {
            let frame = shape.kind.isLine ? shape.rect : shape.rect.insetBy(dx: -editor.size / 2, dy: -editor.size / 2)
            drawMarquee(ctx, CGPath(rect: frame, transform: nil), scale: scale)
            drawHandles(ctx, shape.kind.isLine ? [shape.start, shape.end] : Handle.allCases.map { $0.point(in: shape.rect) }, scale: scale)
        }
        if let textView {
            drawMarquee(ctx, CGPath(rect: textView.frame.insetBy(dx: -4 / scale, dy: -4 / scale), transform: nil), scale: scale)
        }
    }

    private var isResizing: Bool {
        if case .resize = gesture { true } else { false }
    }

    private func drawMarquee(_ ctx: CGContext, _ path: CGPath, scale: CGFloat) {
        let width = 1 / scale
        ctx.saveGState()
        ctx.setLineWidth(width)
        ctx.setStrokeColor(.white)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [4 * width, 4 * width])
        ctx.setStrokeColor(.black)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// White dots with an accent ring, the same size on screen at any zoom.
    private func drawHandles(_ ctx: CGContext, _ points: [CGPoint], scale: CGFloat) {
        let radius = Self.handleSize / 2 / scale
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: NSColor.black.withAlphaComponent(0.3).cgColor)
        ctx.setFillColor(.white)
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.5 / scale)
        for point in points {
            let dot = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
            ctx.fillEllipse(in: dot)
            ctx.strokeEllipse(in: dot)
        }
        ctx.restoreGState()
    }

    private func drawPixelGrid(_ ctx: CGContext, in area: CGRect, scale: CGFloat) {
        let path = CGMutablePath()
        for x in stride(from: area.minX.rounded(.down), through: area.maxX, by: 1) {
            path.move(to: CGPoint(x: x, y: area.minY))
            path.addLine(to: CGPoint(x: x, y: area.maxY))
        }
        for y in stride(from: area.minY.rounded(.down), through: area.maxY, by: 1) {
            path.move(to: CGPoint(x: area.minX, y: y))
            path.addLine(to: CGPoint(x: area.maxX, y: y))
        }
        ctx.saveGState()
        ctx.setLineWidth(1 / scale)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.12).cgColor)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: Cursors

    override func resetCursorRects() {
        let area = visibleRect
        switch editor.tool {
        case .select:
            addCursorRect(area, cursor: .crosshair)
            if let rect = document.selection.rect {
                addCursorRect(rect.intersection(area), cursor: .openHand)
                addHandleCursors(Handle.allCases.map { ($0, $0.point(in: rect)) })
            }
        case .shape:
            addCursorRect(area, cursor: .crosshair)
            if let shape = pendingShape {
                addCursorRect(shape.rect.intersection(area), cursor: .openHand)
                if shape.kind.isLine {
                    addHandleCursors([(.left, shape.start), (.right, shape.end)], cursor: .crosshair)
                } else {
                    addHandleCursors(Handle.allCases.map { ($0, $0.point(in: shape.rect)) })
                }
            }
        case .text:
            addCursorRect(area, cursor: .iBeam)
        case .brush, .marker, .spray, .eraser:
            addCursorRect(area, cursor: brushCursor())
        case .pencil, .fill, .eyedropper:
            addCursorRect(area, cursor: .crosshair)
        }
    }

    private func addHandleCursors(_ handles: [(Handle, CGPoint)], cursor: NSCursor? = nil) {
        let half = Self.handleHitSize / 2 / magnification
        for (handle, point) in handles {
            addCursorRect(CGRect(x: point.x - half, y: point.y - half, width: half * 2, height: half * 2), cursor: cursor ?? handle.cursor)
        }
    }

    /// A circle the size of the brush on screen; a crosshair when that is too small to see.
    private func brushCursor() -> NSCursor {
        let diameter = min(editor.size * magnification, 256)
        guard diameter >= 6 else { return .crosshair }
        let side = ceil(diameter) + 4
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let circle = NSBezierPath(ovalIn: NSRect(x: (side - diameter) / 2, y: (side - diameter) / 2, width: diameter, height: diameter))
            NSColor.white.withAlphaComponent(0.8).setStroke()
            circle.lineWidth = 3
            circle.stroke()
            NSColor.black.setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: side / 2, y: side / 2))
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) { trackPointer(location(event)) }
    override func mouseExited(with event: NSEvent) { editor.pointer.location = nil }
    override func mouseDown(with event: NSEvent) { press(event, secondary: event.modifierFlags.contains(.control)) }
    override func rightMouseDown(with event: NSEvent) { press(event, secondary: true) }
    override func mouseDragged(with event: NSEvent) { drag(event) }
    override func rightMouseDragged(with event: NSEvent) { drag(event) }
    override func mouseUp(with event: NSEvent) { release() }
    override func rightMouseUp(with event: NSEvent) { release() }

    private func trackPointer(_ point: CGPoint) {
        editor.pointer.location = bounds.contains(point)
            ? CGPoint(x: point.x.rounded(.down), y: point.y.rounded(.down))
            : nil
    }

    private func location(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    /// Rounds to the pixel grid and keeps the point on the canvas.
    private func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x.rounded(), 0), bounds.width), y: min(max(point.y.rounded(), 0), bounds.height))
    }

    private func handle(at point: CGPoint, of rect: CGRect) -> Handle? {
        let reach = Self.handleHitSize / 2 / magnification
        return Handle.allCases.first { hypot($0.point(in: rect).x - point.x, $0.point(in: rect).y - point.y) <= reach }
    }

    private func press(_ event: NSEvent, secondary: Bool) {
        if textView == nil { window?.makeFirstResponder(self) }
        if !editor.hasTouchedCanvas { editor.hasTouchedCanvas = true }
        let point = location(event)
        let main = secondary ? editor.secondary : editor.primary
        let shift = event.modifierFlags.contains(.shift)

        switch editor.tool {
        case .select:
            if let rect = document.selection.rect, let grip = handle(at: point, of: rect) {
                document.liftSelection()
                gesture = .resize(grip, original: rect)
            } else if document.selection.contains(point) {
                document.liftSelection()
                gesture = .move(last: point)
            } else {
                document.deselect()
                switch editor.selectionShape {
                case .rectangle:
                    gesture = .select(start: clamped(point))
                case .lasso:
                    let path = CGMutablePath()
                    path.move(to: clamped(point))
                    lasso = path
                    gesture = .lasso
                }
            }
        case .pencil, .brush, .marker, .spray, .eraser:
            switch editor.tool {
            case .eraser: beginPass(alpha: 1, blend: .destinationOut)
            case .marker: beginPass(alpha: main.alpha * 0.5, blend: .normal)
            default: beginPass(alpha: main.alpha, blend: .normal)
            }
            let color = editor.tool == .eraser ? CGColor.black : main.copy(alpha: 1)!
            gesture = .paint(last: point, color: color)
            paint(from: point, to: point, color: color)
            if editor.tool == .spray { startSpraying() }
        case .shape:
            if let shape = pendingShape {
                if shape.kind.isLine {
                    let reach = Self.handleHitSize / 2 / magnification
                    if hypot(shape.start.x - point.x, shape.start.y - point.y) <= reach { gesture = .shapeEndpoint(isStart: true); return }
                    if hypot(shape.end.x - point.x, shape.end.y - point.y) <= reach { gesture = .shapeEndpoint(isStart: false); return }
                } else if let grip = handle(at: point, of: shape.rect) {
                    gesture = .shapeHandle(grip, original: shape.rect)
                    return
                }
                if shape.rect.insetBy(dx: -editor.size / 2 - 4, dy: -editor.size / 2 - 4).contains(point) {
                    gesture = .shapeMove(last: point)
                    return
                }
                commitShape()
            }
            beginPass(alpha: 1, blend: .normal, name: String(localized: "Фигура"))
            pendingShape = PendingShape(kind: editor.shape, start: point, end: point, swapsColors: secondary)
            gesture = .shape(constrains: shift)
        case .fill:
            document.fill(at: point, color: main, tolerance: editor.tolerance)
        case .eyedropper:
            editor.pickColor(at: point, secondary: secondary)
        case .text:
            if textView != nil { endTextEditing() } else { beginText(at: point) }
        }
    }

    private func drag(_ event: NSEvent) {
        guard let gesture else { return }
        autoscroll(with: event)
        let point = location(event)
        let shift = event.modifierFlags.contains(.shift)
        trackPointer(point)
        switch gesture {
        case .paint(let last, let color):
            paint(from: last, to: point, color: color)
            self.gesture = .paint(last: point, color: color)
        case .shape:
            guard var shape = pendingShape else { return }
            shape.end = shift ? constrained(shape.kind, from: shape.start, to: point) : point
            pendingShape = shape
            renderPendingShape()
        case .shapeMove(let last):
            guard var shape = pendingShape else { return }
            let dx = point.x - last.x, dy = point.y - last.y
            shape.start = CGPoint(x: shape.start.x + dx, y: shape.start.y + dy)
            shape.end = CGPoint(x: shape.end.x + dx, y: shape.end.y + dy)
            pendingShape = shape
            self.gesture = .shapeMove(last: point)
            renderPendingShape()
        case .shapeHandle(let grip, let original):
            let rect = grip.resize(original, to: point, keepsAspect: shift)
            pendingShape?.start = rect.origin
            pendingShape?.end = CGPoint(x: rect.maxX, y: rect.maxY)
            renderPendingShape()
        case .shapeEndpoint(let isStart):
            guard var shape = pendingShape else { return }
            if isStart {
                shape.start = shift ? constrained(shape.kind, from: shape.end, to: point) : point
            } else {
                shape.end = shift ? constrained(shape.kind, from: shape.start, to: point) : point
            }
            pendingShape = shape
            renderPendingShape()
        case .select(let start):
            let end = clamped(point)
            let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
            document.selection = .area(Region(rect: rect))
        case .lasso:
            lasso?.addLine(to: clamped(point))
            needsDisplay = true
        case .move(let last):
            let offset = CGVector(dx: (point.x - last.x).rounded(), dy: (point.y - last.y).rounded())
            guard offset != .zero else { return }
            document.moveSelection(by: offset)
            self.gesture = .move(last: CGPoint(x: last.x + offset.dx, y: last.y + offset.dy))
        case .resize(let grip, let original):
            document.resizeSelection(to: grip.resize(original, to: point, keepsAspect: shift))
        }
    }

    private func release() {
        sprayTimer?.invalidate()
        sprayTimer = nil
        let finished = gesture
        gesture = nil
        switch finished {
        case .paint:
            commitPass()
        case .shape:
            // A click without a drag draws nothing; otherwise the shape stays editable.
            if let shape = pendingShape, shape.start == shape.end { discardShape() }
        case .select:
            if document.selection.rect?.isEmpty == true { document.selection = .none }
        case .lasso:
            if let path = lasso {
                path.closeSubpath()
                let rect = path.boundingBoxOfPath.intersection(bounds).integral
                document.selection = rect.width >= 2 && rect.height >= 2 ? .area(Region(rect: rect, path: path.copy())) : .none
            }
            lasso = nil
        case .shapeMove, .shapeHandle, .shapeEndpoint, .move, .resize, nil:
            break
        }
        refresh()
    }

    // MARK: Strokes and shapes

    private func beginPass(alpha: CGFloat, blend: CGBlendMode, name: String? = nil) {
        if scratch?.width != Int(bounds.width) || scratch?.height != Int(bounds.height) {
            scratch = Bitmap.context(bounds.size)
        }
        pass = Pass(alpha: alpha, blend: blend, name: name ?? editor.tool.title)
    }

    private func commitPass() {
        guard let finished = pass, let scratch else { return }
        pass = nil
        guard !finished.dirty.isNull else { return }
        let rect = finished.dirty.intersection(bounds).integral
        if !rect.isEmpty, let image = scratch.makeImage()?.cropping(to: rect) {
            let overlay = ImageDocument.Overlay(image: image, alpha: finished.alpha, blend: finished.blend)
            document.paint(overlay, in: rect, name: finished.name)
        }
        scratch.clear(finished.dirty)
        setNeedsDisplay(finished.dirty)
    }

    private func markDirty(_ rect: CGRect) {
        guard var current = pass else { return }
        current.dirty = current.dirty.union(rect)
        pass = current
        setNeedsDisplay(rect)
    }

    private func paint(from a: CGPoint, to b: CGPoint, color: CGColor) {
        guard let ctx = scratch else { return }
        let width = editor.size
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        let pad = width / 2 + 2
        var dirty = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            .insetBy(dx: -pad, dy: -pad)

        switch editor.tool {
        case .pencil:
            // Hard pixels: odd widths sit on pixel centers, even widths on pixel corners.
            func snap(_ p: CGPoint) -> CGPoint {
                Int(width) % 2 == 1
                    ? CGPoint(x: p.x.rounded(.down) + 0.5, y: p.y.rounded(.down) + 0.5)
                    : CGPoint(x: p.x.rounded(), y: p.y.rounded())
            }
            ctx.setShouldAntialias(false)
            ctx.setLineCap(.square)
            let (a, b) = (snap(a), snap(b))
            if a == b {
                ctx.fill(CGRect(x: a.x - width / 2, y: a.y - width / 2, width: width, height: width))
            } else {
                ctx.move(to: a)
                ctx.addLine(to: b)
                ctx.strokePath()
            }
        case .spray:
            let radius = width / 2
            for _ in 0..<max(4, Int(radius * radius * 0.12)) {
                let angle = CGFloat.random(in: 0..<(2 * .pi))
                let distance = radius * CGFloat.random(in: 0...1).squareRoot()
                ctx.fill(CGRect(x: (b.x + distance * cos(angle)).rounded(.down), y: (b.y + distance * sin(angle)).rounded(.down), width: 1, height: 1))
            }
            dirty = CGRect(x: b.x - radius, y: b.y - radius, width: width, height: width).insetBy(dx: -2, dy: -2)
        default:
            if a == b {
                ctx.fillEllipse(in: CGRect(x: a.x - width / 2, y: a.y - width / 2, width: width, height: width))
            } else {
                ctx.move(to: a)
                ctx.addLine(to: b)
                ctx.strokePath()
            }
        }
        markDirty(dirty)
    }

    private func startSpraying() {
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, case .paint(let last, let color) = self.gesture else { return }
                self.paint(from: last, to: last, color: color)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        sprayTimer = timer
    }

    /// Shift-drag: lines snap to 45°, other shapes become square.
    private func constrained(_ kind: ShapeKind, from start: CGPoint, to point: CGPoint) -> CGPoint {
        let dx = point.x - start.x, dy = point.y - start.y
        if kind.isLine {
            let step = CGFloat.pi / 4
            let angle = (atan2(dy, dx) / step).rounded() * step
            let length = hypot(dx, dy)
            return CGPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle))
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }

    /// Redraws the editable shape with the current colors, width and fill style.
    private func renderPendingShape() {
        guard let shape = pendingShape, let ctx = scratch, var current = pass else { return }
        if !current.dirty.isNull {
            ctx.clear(current.dirty)
            setNeedsDisplay(current.dirty)
        }
        let width = editor.size
        let stroke = shape.swapsColors ? editor.secondary : editor.primary
        let fill = shape.swapsColors ? editor.primary : editor.secondary
        let path = shape.kind.path(from: shape.start, to: shape.end, width: width)
        let mode = shape.kind.isLine ? .outline : editor.fillMode
        ctx.saveGState()
        ctx.setLineWidth(width)
        ctx.setLineJoin([.rectangle, .rightTriangle].contains(shape.kind) ? .miter : .round)
        ctx.setLineCap(.round)
        if mode != .outline {
            ctx.setFillColor(mode == .fill ? stroke : fill)
            ctx.addPath(path)
            ctx.fillPath()
        }
        if mode != .fill {
            ctx.setStrokeColor(stroke)
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()
        current.dirty = path.boundingBoxOfPath.insetBy(dx: -width - 2, dy: -width - 2)
        pass = current
        // The frame and grips are drawn outside the shape itself.
        setNeedsDisplay(current.dirty.insetBy(dx: -20 / magnification, dy: -20 / magnification))
    }

    /// Draws the editable shape into the layer.
    private func commitShape() {
        guard pendingShape != nil else { return }
        pendingShape = nil
        commitPass()
        refresh()
    }

    private func discardShape() {
        pendingShape = nil
        if let dirty = pass?.dirty, !dirty.isNull { scratch?.clear(dirty) }
        pass = nil
        needsDisplay = true
    }

    /// Finishes text or a shape that is still being edited.
    func commitPending() {
        endTextEditing()
        commitShape()
    }

    // MARK: Text

    private func beginText(at point: CGPoint) {
        let textView = NSTextView(frame: CGRect(origin: point, size: CGSize(width: 4, height: 4)))
        textView.isRichText = false
        textView.allowsUndo = false
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.delegate = self
        addSubview(textView)
        self.textView = textView
        applyTextStyle(to: textView)
        window?.makeFirstResponder(textView)
        needsDisplay = true
    }

    private func applyTextStyle(to textView: NSTextView) {
        let attributes = editor.textAttributes
        let font = editor.font
        let color = NSColor(cgColor: editor.primary) ?? .black
        textView.font = font
        textView.textColor = color
        textView.insertionPointColor = color
        textView.typingAttributes = attributes
        if let storage = textView.textStorage {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        }
        textView.minSize = CGSize(width: 4, height: NSLayoutManager().defaultLineHeight(for: font))
        textView.sizeToFit()
    }

    /// Draws the text being typed into the active layer.
    func endTextEditing() {
        guard let textView else { return }
        self.textView = nil
        let text = NSAttributedString(attributedString: textView.attributedString())
        let origin = textView.frame.origin
        textView.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
        if !text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document.drawText(text, at: origin)
        }
    }

    func textDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else { return false }
        endTextEditing()
        return true
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
            return super.keyDown(with: event)
        }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 51, 117:
            if pendingShape != nil { discardShape() } else { document.deleteSelection() }
        case 53, 36, 76:
            if pendingShape != nil { commitShape() } else { document.deselect() }
        case 123: nudge(dx: -step, dy: 0)
        case 124: nudge(dx: step, dy: 0)
        case 125: nudge(dx: 0, dy: step)
        case 126: nudge(dx: 0, dy: -step)
        case 7: editor.swapColors()
        case 33, 30:
            guard editor.hasSize else { return NSSound.beep() }
            let delta = max(1, (editor.size * 0.15).rounded())
            editor.size = min(200, max(1, editor.size + (event.keyCode == 30 ? delta : -delta)))
        default:
            if let tool = Tool.allCases.first(where: { $0.key.code == event.keyCode }) {
                editor.tool = tool
            } else {
                super.keyDown(with: event)
            }
        }
    }

    private func nudge(dx: CGFloat, dy: CGFloat) {
        if var shape = pendingShape {
            shape.start = CGPoint(x: shape.start.x + dx, y: shape.start.y + dy)
            shape.end = CGPoint(x: shape.end.x + dx, y: shape.end.y + dy)
            pendingShape = shape
            renderPendingShape()
            return
        }
        guard document.selection.rect != nil else { return NSSound.beep() }
        document.moveSelection(by: CGVector(dx: dx, dy: dy))
    }

    // MARK: Edit menu

    @objc func copy(_ sender: Any?) { editor.copy() }
    @objc func cut(_ sender: Any?) { editor.cut() }
    @objc func paste(_ sender: Any?) { editor.paste() }
    @objc func delete(_ sender: Any?) { document.deleteSelection() }
    override func selectAll(_ sender: Any?) { editor.selectAll() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(cut(_:)), #selector(delete(_:)): document.selection.rect != nil
        case #selector(paste(_:)): Clipboard.hasImage
        default: true
        }
    }

    // MARK: Drag and drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        NSImage.canInit(with: sender.draggingPasteboard) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let image = Clipboard.image(from: sender.draggingPasteboard) else { return false }
        editor.insert(image, centeredAt: convert(sender.draggingLocation, from: nil))
        return true
    }
}

/// Keeps the canvas centered when it is smaller than the window, casts its shadow,
/// and carries the grips that resize the canvas, as in Paint: the right edge, the
/// bottom edge and the corner between them, with the top left staying put.
final class CenteringClipView: NSClipView {
    private enum Grip: CaseIterable {
        case right, bottom, corner

        var cursor: NSCursor {
            switch self {
            case .right: Handle.right.cursor
            case .bottom: Handle.bottom.cursor
            case .corner: Handle.bottomRight.cursor
            }
        }
    }

    /// A canvas resize in progress: the new size and whether an edge clings to the picture.
    private struct Drag {
        let grip: Grip
        let original: CGSize
        let content: CGRect?
        var size: CGSize
        var clings = (width: false, height: false)
    }

    private var drag: Drag?
    private var canvas: CanvasView? { documentView as? CanvasView }
    private var magnification: CGFloat { enclosingScrollView?.magnification ?? 1 }

    /// Grip centers sit just outside the canvas so they never cover the picture.
    private func center(of grip: Grip, in frame: CGRect) -> CGPoint {
        let gap = 7 / magnification
        return switch grip {
        case .right: CGPoint(x: frame.maxX + gap, y: frame.midY)
        case .bottom: CGPoint(x: frame.midX, y: frame.maxY + gap)
        case .corner: CGPoint(x: frame.maxX + gap, y: frame.maxY + gap)
        }
    }

    private func grip(at point: CGPoint) -> Grip? {
        guard let frame = documentView?.frame else { return nil }
        let reach = 9 / magnification
        return Grip.allCases.first {
            let c = center(of: $0, in: frame)
            return abs(c.x - point.x) <= reach && abs(c.y - point.y) <= reach
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let canvas = documentView?.frame, let ctx = NSGraphicsContext.current?.cgContext else { return }
        // Shadow offset and blur are in screen space, so they look the same at any zoom.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 18, color: NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(canvas)
        ctx.restoreGState()

        let scale = magnification
        let radius = 4.5 / scale
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: NSColor.black.withAlphaComponent(0.3).cgColor)
        ctx.setFillColor(.white)
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.5 / scale)
        for grip in Grip.allCases {
            let c = center(of: grip, in: canvas)
            let dot = CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
            ctx.fillEllipse(in: dot)
            ctx.strokeEllipse(in: dot)
        }
        ctx.restoreGState()

        if let drag { drawPreview(ctx, drag, origin: canvas.origin, scale: scale) }
    }

    /// The new canvas outline, accent-colored while it clings to the picture, and its size.
    private func drawPreview(_ ctx: CGContext, _ drag: Drag, origin: CGPoint, scale: CGFloat) {
        let rect = CGRect(origin: origin, size: drag.size)
        let clings = drag.clings.width || drag.clings.height
        ctx.saveGState()
        ctx.setLineWidth((clings ? 2 : 1) / scale)
        ctx.setStrokeColor(clings ? NSColor.controlAccentColor.cgColor : NSColor.labelColor.cgColor)
        ctx.setLineDash(phase: 0, lengths: [5 / scale, 3 / scale])
        ctx.stroke(rect)
        ctx.restoreGState()

        let label = NSAttributedString(string: "\(Int(drag.size.width)) × \(Int(drag.size.height))", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11 / scale, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let textSize = label.size()
        let pad = CGSize(width: 7 / scale, height: 3 / scale)
        let bubble = CGRect(
            x: rect.maxX + 12 / scale, y: rect.maxY + 12 / scale,
            width: textSize.width + pad.width * 2, height: textSize.height + pad.height * 2
        )
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: bubble, xRadius: bubble.height / 2, yRadius: bubble.height / 2).fill()
        label.draw(at: CGPoint(x: bubble.minX + pad.width, y: bubble.minY + pad.height))
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let frame = documentView?.frame else { return }
        let reach = 9 / magnification
        for grip in Grip.allCases {
            let c = center(of: grip, in: frame)
            addCursorRect(CGRect(x: c.x - reach, y: c.y - reach, width: reach * 2, height: reach * 2), cursor: grip.cursor)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let canvas, let grip = grip(at: point) else { return super.mouseDown(with: event) }
        canvas.commitPending()
        let document = canvas.editor.document
        // Commit a floating selection first so the picture it clings to is final.
        document.deselect()
        drag = Drag(grip: grip, original: document.size, content: document.flattened().contentBounds(), size: document.size)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var current = drag, let origin = documentView?.frame.origin else { return super.mouseDragged(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        let reach = 8 / magnification
        /// Rounds to whole pixels and clings to the picture's edge or the old size within reach.
        func length(_ value: CGFloat, targets: [CGFloat]) -> (CGFloat, Bool) {
            if let target = targets.first(where: { abs($0 - value) <= reach }) { return (target, true) }
            return (min(16384, max(1, value.rounded())), false)
        }
        if current.grip != .bottom {
            let (width, clings) = length(point.x - origin.x, targets: [current.content?.maxX, current.original.width].compactMap { $0 })
            current.size.width = width
            current.clings.width = clings && width != current.original.width
        }
        if current.grip != .right {
            let (height, clings) = length(point.y - origin.y, targets: [current.content?.maxY, current.original.height].compactMap { $0 })
            current.size.height = height
            current.clings.height = clings && height != current.original.height
        }
        drag = current
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let finished = drag else { return super.mouseUp(with: event) }
        drag = nil
        needsDisplay = true
        canvas?.editor.resizeCanvas(to: finished.size, anchor: .topLeading)
    }

    /// Centers a canvas smaller than the window; a larger one scrolls a little past
    /// its edges so the resize grips stay reachable.
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentFrame = documentView?.frame else { return rect }
        let margin = 28 / magnification
        if rect.width > documentFrame.width {
            rect.origin.x = (documentFrame.width - rect.width) / 2
        } else {
            rect.origin.x = min(max(proposedBounds.origin.x, -margin), documentFrame.width - rect.width + margin)
        }
        if rect.height > documentFrame.height {
            rect.origin.y = (documentFrame.height - rect.height) / 2
        } else {
            rect.origin.y = min(max(proposedBounds.origin.y, -margin), documentFrame.height - rect.height + margin)
        }
        return rect
    }
}

struct CanvasScrollView: NSViewRepresentable {
    @ObservedObject var editor: Editor
    @ObservedObject var document: ImageDocument

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.contentView = CenteringClipView()
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.02
        scrollView.maxMagnification = 32
        scrollView.backgroundColor = .underPageBackgroundColor
        let canvas = CanvasView(editor: editor)
        scrollView.documentView = canvas
        editor.canvas = canvas
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        editor.canvas?.refresh()
    }
}
