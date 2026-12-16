import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum Tool: String, CaseIterable, Identifiable {
    case select, pencil, brush, marker, spray, eraser, fill, eyedropper, shape, text

    static let groups: [[Tool]] = [[.select], [.pencil, .brush, .marker, .spray, .eraser], [.fill, .eyedropper], [.shape, .text]]

    var id: Self { self }

    var title: String {
        switch self {
        case .select: String(localized: "Выделение")
        case .pencil: String(localized: "Карандаш")
        case .brush: String(localized: "Кисть")
        case .marker: String(localized: "Маркер")
        case .spray: String(localized: "Распылитель")
        case .eraser: String(localized: "Ластик")
        case .fill: String(localized: "Заливка")
        case .eyedropper: String(localized: "Пипетка")
        case .shape: String(localized: "Фигуры")
        case .text: String(localized: "Текст")
        }
    }

    var symbol: String {
        switch self {
        case .select: "rectangle.dashed"
        case .pencil: "pencil"
        case .brush: "paintbrush.pointed"
        case .marker: "highlighter"
        case .spray: "aqi.medium"
        case .eraser: "eraser"
        case .fill: "drop.halffull"
        case .eyedropper: "eyedropper"
        case .shape: "square.on.circle"
        case .text: "textformat"
        }
    }

    /// The shortcut letter, matched by physical key so it works in any keyboard layout.
    var key: (letter: String, code: UInt16) {
        switch self {
        case .select: ("M", 46)
        case .pencil: ("P", 35)
        case .brush: ("B", 11)
        case .marker: ("H", 4)
        case .spray: ("A", 0)
        case .eraser: ("E", 14)
        case .fill: ("G", 5)
        case .eyedropper: ("I", 34)
        case .shape: ("U", 32)
        case .text: ("T", 17)
        }
    }
}

enum ShapeKind: CaseIterable, Identifiable {
    case line, arrow, rectangle, roundedRectangle, ellipse, triangle, rightTriangle, diamond, pentagon, hexagon, star, heart, bubble

    var id: Self { self }
    var isLine: Bool { self == .line || self == .arrow }

    var title: String {
        switch self {
        case .line: String(localized: "Линия")
        case .arrow: String(localized: "Стрелка")
        case .rectangle: String(localized: "Прямоугольник")
        case .roundedRectangle: String(localized: "Скруглённый прямоугольник")
        case .ellipse: String(localized: "Эллипс")
        case .triangle: String(localized: "Треугольник")
        case .rightTriangle: String(localized: "Прямоугольный треугольник")
        case .diamond: String(localized: "Ромб")
        case .pentagon: String(localized: "Пятиугольник")
        case .hexagon: String(localized: "Шестиугольник")
        case .star: String(localized: "Звезда")
        case .heart: String(localized: "Сердце")
        case .bubble: String(localized: "Выноска")
        }
    }

    var symbol: String {
        switch self {
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .roundedRectangle: "app"
        case .ellipse: "circle"
        case .triangle: "triangle"
        case .rightTriangle: "triangle.righthalf.filled"
        case .diamond: "diamond"
        case .pentagon: "pentagon"
        case .hexagon: "hexagon"
        case .star: "star"
        case .heart: "heart"
        case .bubble: "bubble.left"
        }
    }
}

enum SelectionShape: CaseIterable, Identifiable {
    case rectangle, lasso

    var id: Self { self }

    var title: String {
        switch self {
        case .rectangle: String(localized: "Прямоугольное")
        case .lasso: String(localized: "Произвольное")
        }
    }

    var symbol: String {
        switch self {
        case .rectangle: "rectangle.dashed"
        case .lasso: "lasso"
        }
    }
}

/// Which size the resize sheet changes.
enum ResizeTarget: Identifiable {
    case image, canvas

    var id: Self { self }
}

/// The canvas pixel under the mouse; kept apart from `Editor` so mouse moves
/// redraw only the label that shows it.
@MainActor
final class PointerTracker: ObservableObject {
    @Published var location: CGPoint?
}

enum FillMode: CaseIterable, Identifiable {
    case outline, fill, both

    var id: Self { self }

    var title: String {
        switch self {
        case .outline: String(localized: "Контур")
        case .fill: String(localized: "Заливка")
        case .both: String(localized: "Оба")
        }
    }
}

/// Per-window editing state: the current tool and its settings, plus actions that
/// need both the document and the canvas.
@MainActor
final class Editor: ObservableObject {
    static let palette: [CGColor] = [
        NSColor.black, NSColor(white: 0.4, alpha: 1), NSColor(white: 0.75, alpha: 1), NSColor.white,
        .systemRed, .systemOrange, .systemYellow, .systemGreen,
        .systemMint, .systemCyan, .systemBlue, .systemIndigo,
        .systemPurple, .systemPink, .systemBrown, NSColor(srgbRed: 1, green: 0.85, blue: 0.7, alpha: 1),
    ].map { $0.usingColorSpace(.sRGB)!.cgColor }

    let document: ImageDocument
    weak var canvas: CanvasView?
    private var documentChanges: AnyCancellable?

    @Published var tool = Tool.brush {
        didSet { toolChanged(from: oldValue) }
    }
    private var previousTool = Tool.brush
    @Published var primary = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    @Published var secondary = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    @Published private var sizes: [Tool: CGFloat] = [.pencil: 1, .brush: 8, .marker: 20, .spray: 24, .eraser: 20, .shape: 4]
    @Published var shape = ShapeKind.rectangle
    @Published var fillMode = FillMode.outline
    @Published var tolerance = 0.15
    @Published var selectionShape = SelectionShape.rectangle
    @Published var fontSize: CGFloat = 36
    /// nil is the system font.
    @Published var fontFamily: String?
    @Published var bold = false
    @Published var italic = false
    @Published var underline = false
    @Published var showsPixelGrid = true
    @Published var zoom: CGFloat = 1
    @Published var isRemovingBackground = false
    @Published var resizing: ResizeTarget?
    /// Hides the welcome card as soon as work starts, before anything is committed.
    @Published var hasTouchedCanvas = false
    let pointer = PointerTracker()
    @Published var errorMessage: String?

    init(document: ImageDocument) {
        self.document = document
        documentChanges = document.objectWillChange.sink { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send() }
        }
    }

    /// The stroke width of the current tool.
    var size: CGFloat {
        get { sizes[tool] ?? 1 }
        set { sizes[tool] = newValue }
    }

    var hasSize: Bool { sizes[tool] != nil }

    var font: NSFont {
        var traits: NSFontTraitMask = []
        if bold { traits.insert(.boldFontMask) }
        if italic { traits.insert(.italicFontMask) }
        let base = fontFamily.flatMap {
            NSFontManager.shared.font(withFamily: $0, traits: traits, weight: 5, size: fontSize)
        } ?? NSFont.systemFont(ofSize: fontSize)
        return NSFontManager.shared.convert(base, toHaveTrait: traits)
    }

    var textAttributes: [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: NSColor(cgColor: primary) ?? .black,
            .underlineStyle: underline ? NSUnderlineStyle.single.rawValue : 0,
        ]
    }

    private func toolChanged(from old: Tool) {
        guard tool != old else { return }
        previousTool = old
        canvas?.commitPending()
        if tool != .select { document.deselect() }
        canvas?.refresh()
    }

    func swapColors() {
        (primary, secondary) = (secondary, primary)
    }

    func pickColor(at point: CGPoint, secondary isSecondary: Bool) {
        guard let color = document.color(at: point) else { return }
        if isSecondary { secondary = color } else { primary = color }
        if previousTool != .eyedropper { tool = previousTool }
    }

    // MARK: Clipboard

    func copy() {
        let image: CGImage? = switch document.selection {
        case .none: document.flattened()
        case .area(let region): region.cut(from: document.activeLayer.image)
        case .floating(let floating): floating.rendered
        }
        guard let image else { return NSSound.beep() }
        Clipboard.write(image)
    }

    func cut() {
        guard document.selection.rect != nil else { return NSSound.beep() }
        copy()
        document.deleteSelection()
    }

    func paste() {
        guard let image = Clipboard.image() else { return NSSound.beep() }
        insert(image, centeredAt: nil)
    }

    /// Places an image as a floating selection, or makes it the whole picture
    /// when the document is still blank.
    func insert(_ image: CGImage, centeredAt point: CGPoint?) {
        canvas?.commitPending()
        let replacesBlank = document.isPristine
        let origin = point.map { CGPoint(x: $0.x - CGFloat(image.width) / 2, y: $0.y - CGFloat(image.height) / 2) }
            ?? canvas?.visibleRect.origin ?? .zero
        if !replacesBlank { tool = .select }
        document.paste(image, at: origin)
        if replacesBlank { canvas?.zoomToFit() }
    }

    func selectAll() {
        canvas?.commitPending()
        tool = .select
        document.selectAll()
    }

    // MARK: Image

    func crop() {
        canvas?.commitPending()
        document.cropToSelection()
        canvas?.zoomToFit()
    }

    func orient(_ orientation: Orientation) {
        canvas?.commitPending()
        document.orient(orientation)
    }

    func resize(to size: CGSize) {
        canvas?.commitPending()
        document.resize(to: size)
    }

    func resizeCanvas(to size: CGSize, anchor: UnitPoint) {
        canvas?.commitPending()
        document.resizeCanvas(to: size, anchor: anchor)
    }

    func pasteFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = String(localized: "Выберите изображение для вставки")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = ImageLoader.image(url: url) else {
            errorMessage = String(localized: "Не удалось прочитать изображение «\(url.lastPathComponent)».")
            return
        }
        insert(image, centeredAt: nil)
    }

    func print() {
        canvas?.commitPending()
        let image = NSImage(cgImage: document.flattened(), size: document.size)
        let view = NSImageView(frame: CGRect(origin: .zero, size: document.size))
        view.image = image
        view.imageScaling = .scaleProportionallyUpOrDown
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        info.orientation = document.size.width > document.size.height ? .landscape : .portrait
        let operation = NSPrintOperation(view: view, printInfo: info)
        if let window = canvas?.window {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }

    func removeBackground() {
        canvas?.commitPending()
        document.deselect()
        let layer = document.activeLayer
        let id = layer.id, image = layer.image
        isRemovingBackground = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                try BackgroundRemover.removeBackground(from: image)
            }.result
            isRemovingBackground = false
            switch result {
            case .success(let cutout?):
                document.replaceLayer(id, with: cutout, name: String(localized: "Удаление фона"))
            case .success(nil):
                errorMessage = String(localized: "На изображении не нашлось объекта, который можно отделить от фона.")
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }
}
