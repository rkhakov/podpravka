import SwiftUI

struct InspectorView: View {
    @ObservedObject var editor: Editor
    @ObservedObject var document: ImageDocument
    @State private var opacityStart: ImageDocument.State?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    slotButton("Основной", editor.primary, slot: .primary)
                    slotButton("Дополнительный", editor.secondary, slot: .secondary)
                    Button { editor.swapColors() } label: { Image(systemName: "arrow.left.arrow.right") }
                        .buttonStyle(.borderless)
                        .help("Поменять местами (X)")
                }
                ColorChooser(color: colorSlot == .primary ? $editor.primary : $editor.secondary)
            } header: {
                Label("Цвет", systemImage: "paintpalette")
            }

            Section {
                toolOptions
            } header: {
                Label(editor.tool.title, systemImage: editor.tool.symbol)
            }

            Section {
                ForEach(document.layers.reversed()) { layer in
                    LayerRow(layer: layer, document: document)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Непрозрачность")
                    HStack {
                        Slider(
                            value: Binding(get: { document.activeLayer.opacity }, set: { document.setActiveOpacity($0) }),
                            in: 0...1
                        ) { editing in
                            if editing {
                                opacityStart = document.state
                            } else if let start = opacityStart {
                                document.finish(String(localized: "Непрозрачность"), from: start)
                                opacityStart = nil
                            }
                        }
                        Text("\(Int((document.activeLayer.opacity * 100).rounded()))%").frame(width: 40, alignment: .trailing)
                    }
                }
                .monospacedDigit()
                layerButtons
            } header: {
                Label("Слои", systemImage: "square.3.layers.3d.down.right")
            }
        }
        .formStyle(.grouped)
        .animation(.snappy, value: editor.tool)
    }

    private enum ColorSlot { case primary, secondary }
    @State private var colorSlot = ColorSlot.primary

    /// One of the two color slots; the palette below edits the chosen one.
    private func slotButton(_ title: LocalizedStringKey, _ color: CGColor, slot: ColorSlot) -> some View {
        let isChosen = colorSlot == slot
        return Button { colorSlot = slot } label: {
            VStack(spacing: 5) {
                Circle()
                    .fill(Color(cgColor: color))
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.2)))
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                Text(title).font(.caption).lineLimit(1).foregroundStyle(isChosen ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isChosen ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isChosen ? Color.accentColor.opacity(0.7) : .clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var toolOptions: some View {
        switch editor.tool {
        case .select:
            Picker("Выделение", selection: $editor.selectionShape) {
                ForEach(SelectionShape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("Тяните за точки по краям, чтобы изменить размер (с ⇧ — пропорционально). Тяните внутри, чтобы переместить.")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .pencil, .brush, .marker, .spray, .eraser:
            sizeSlider
        case .shape:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(ShapeKind.allCases) { kind in
                    IconChoice(symbol: kind.symbol, title: kind.title, isSelected: editor.shape == kind) { editor.shape = kind }
                }
            }
            if !editor.shape.isLine {
                Picker("Стиль", selection: $editor.fillMode) {
                    ForEach(FillMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("«Оба» — контур основным цветом, заливка дополнительным")
            }
            sizeSlider
        case .fill:
            LabeledContent("Допуск") {
                HStack {
                    Slider(value: $editor.tolerance, in: 0...1)
                    Text("\(Int(editor.tolerance * 100))%").frame(width: 40, alignment: .trailing)
                }
            }
        case .eyedropper:
            Text("Щелчок берёт основной цвет, правый щелчок — дополнительный.")
                .foregroundStyle(.secondary)
        case .text:
            Picker("Шрифт", selection: $editor.fontFamily) {
                Text("Системный").tag(String?.none)
                Divider()
                ForEach(Self.fontFamilies, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            LabeledContent("Размер") {
                HStack {
                    Slider(value: $editor.fontSize, in: 8...200)
                    Text("\(Int(editor.fontSize))").frame(width: 32, alignment: .trailing)
                }
            }
            HStack(spacing: 6) {
                Toggle(isOn: $editor.bold) { Image(systemName: "bold") }.help("Жирный")
                Toggle(isOn: $editor.italic) { Image(systemName: "italic") }.help("Курсив")
                Toggle(isOn: $editor.underline) { Image(systemName: "underline") }.help("Подчёркнутый")
            }
            .toggleStyle(.button)
        }
    }

    private static let fontFamilies = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }

    private var sizeSlider: some View {
        LabeledContent("Толщина") {
            HStack {
                Slider(value: $editor.size, in: 1...200)
                Text("\(Int(editor.size)) px").frame(width: 48, alignment: .trailing)
            }
        }
        .monospacedDigit()
    }

    private var layerButtons: some View {
        HStack(spacing: 12) {
            Button { document.addLayer() } label: { Image(systemName: "plus") }
                .help("Новый слой")
            Button { document.duplicateLayer() } label: { Image(systemName: "plus.square.on.square") }
                .help("Дублировать слой")
            Button { document.deleteLayer() } label: { Image(systemName: "trash") }
                .help("Удалить слой")
                .disabled(document.layers.count < 2)
            Spacer()
            Button { document.moveActiveLayer(up: true) } label: { Image(systemName: "arrow.up") }
                .help("Поднять слой")
                .disabled(document.activeIndex == document.layers.count - 1)
            Button { document.moveActiveLayer(up: false) } label: { Image(systemName: "arrow.down") }
                .help("Опустить слой")
                .disabled(document.activeIndex == 0)
            Button { document.mergeDown() } label: { Image(systemName: "rectangle.compress.vertical") }
                .help("Объединить с нижним")
                .disabled(document.activeIndex == 0)
        }
        .buttonStyle(.borderless)
    }
}

struct LayerRow: View {
    let layer: Layer
    @ObservedObject var document: ImageDocument
    @State private var isHovering = false

    var body: some View {
        let active = layer.id == document.activeLayerID
        HStack(spacing: 10) {
            Button { document.setVisible(layer, !layer.isVisible) } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .frame(width: 18)
                    .foregroundStyle(layer.isVisible ? .primary : .tertiary)
            }
            .buttonStyle(.borderless)
            .help(layer.isVisible ? "Скрыть слой" : "Показать слой")

            Image(decorative: layer.thumbnail(revision: document.revision), scale: 1)
                .resizable()
                .interpolation(.medium)
                .aspectRatio(contentMode: .fit)
                .frame(width: 44, height: 32)
                .background(Checkerboard(cell: 4))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
                .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)

            Text(layer.name)
                .lineLimit(1)
            Spacer()
            if layer.opacity < 1 {
                Text("\(Int((layer.opacity * 100).rounded()))%").foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(active ? Color.accentColor.opacity(0.2) : isHovering ? Color.primary.opacity(0.06) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(.snappy(duration: 0.2), value: active)
        .onTapGesture { document.setActiveLayer(layer.id) }
    }
}

/// An icon button in a grid of choices, highlighted when chosen.
struct IconChoice: View {
    let symbol: String
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(isHovering ? 0.1 : 0.05))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Changes the picture size (scaling it) or the canvas size (cropping or adding room).
struct ResizeSheet: View {
    let original: CGSize
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var target: ResizeTarget
    @State private var width: String
    @State private var height: String
    @State private var keepsAspect = true
    @State private var anchor = UnitPoint.center

    init(original: CGSize, target: ResizeTarget, editor: Editor) {
        self.original = original
        self.editor = editor
        _target = State(initialValue: target)
        _width = State(initialValue: String(Int(original.width)))
        _height = State(initialValue: String(Int(original.height)))
    }

    private var size: CGSize? {
        guard let w = Int(width), let h = Int(height), (1...16384).contains(w), (1...16384).contains(h) else { return nil }
        return CGSize(width: w, height: h)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("", selection: $target) {
                Text("Изображение").tag(ResizeTarget.image)
                Text("Холст").tag(ResizeTarget.canvas)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(target == .image
                 ? "Картинка растянется или сожмётся до нового размера."
                 : "Картинка останется прежней: холст обрежется или получит пустые поля.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Grid(alignment: .leading, verticalSpacing: 10) {
                        GridRow {
                            Text("Ширина:")
                            TextField("", text: widthText).frame(width: 80)
                            Text("пикс.").foregroundStyle(.secondary)
                        }
                        GridRow {
                            Text("Высота:")
                            TextField("", text: heightText).frame(width: 80)
                            Text("пикс.").foregroundStyle(.secondary)
                        }
                    }
                    .labelsHidden()
                    Toggle("Сохранять пропорции", isOn: $keepsAspect)
                    HStack {
                        ForEach([25, 50, 200], id: \.self) { percent in
                            Button("\(percent)%") {
                                width = String(max(1, Int((original.width * CGFloat(percent) / 100).rounded())))
                                height = String(max(1, Int((original.height * CGFloat(percent) / 100).rounded())))
                            }
                        }
                    }
                }
                if target == .canvas {
                    VStack(spacing: 6) {
                        AnchorPicker(anchor: $anchor)
                        Text("Привязка").font(.caption).foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                }
            }

            HStack {
                Spacer()
                Button("Отменить") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Изменить") {
                    if let size {
                        switch target {
                        case .image: editor.resize(to: size)
                        case .canvas: editor.resizeCanvas(to: size, anchor: anchor)
                        }
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(size == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
        .animation(.snappy, value: target)
    }

    /// Text bindings that keep the other side in proportion while the lock is on.
    private var widthText: Binding<String> {
        Binding(get: { width }, set: { value in
            width = value
            if keepsAspect, let w = Double(value) { height = String(max(1, Int((w * original.height / original.width).rounded()))) }
        })
    }

    private var heightText: Binding<String> {
        Binding(get: { height }, set: { value in
            height = value
            if keepsAspect, let h = Double(value) { width = String(max(1, Int((h * original.width / original.height).rounded()))) }
        })
    }
}

/// A 3×3 grid choosing which part of the picture stays in place when the canvas changes.
struct AnchorPicker: View {
    @Binding var anchor: UnitPoint

    private static func name(x: Double, y: Double) -> LocalizedStringKey {
        let names: [[LocalizedStringKey]] = [
            ["Сверху слева", "Сверху по центру", "Сверху справа"],
            ["По центру слева", "По центру", "По центру справа"],
            ["Снизу слева", "Снизу по центру", "Снизу справа"],
        ]
        return names[Int(y * 2)][Int(x * 2)]
    }

    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach([0.0, 0.5, 1.0], id: \.self) { y in
                GridRow {
                    ForEach([0.0, 0.5, 1.0], id: \.self) { x in
                        let point = UnitPoint(x: x, y: y)
                        Button { anchor = point } label: {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(anchor == point ? Color.accentColor : Color.primary.opacity(0.1))
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Self.name(x: x, y: y))
                        .help(Self.name(x: x, y: y))
                    }
                }
            }
        }
    }
}
