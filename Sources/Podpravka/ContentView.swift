import SwiftUI

struct ContentView: View {
    @ObservedObject var document: ImageDocument
    @StateObject private var editor: Editor
    @Environment(\.undoManager) private var undoManager
    @State private var showsInspector = true

    init(document: ImageDocument) {
        self.document = document
        _editor = StateObject(wrappedValue: Editor(document: document))
    }

    var body: some View {
        CanvasScrollView(editor: editor, document: document)
            .ignoresSafeArea(.container, edges: .top)
            .overlay(alignment: .leading) {
                ToolPalette(editor: editor).padding(.leading, 14)
            }
            .overlay(alignment: .bottom) {
                CanvasHUD(editor: editor, document: document).padding(.bottom, 14)
            }
            .overlay {
                if document.isPristine && !editor.hasTouchedCanvas {
                    WelcomeCard(editor: editor).transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.3), value: document.isPristine && !editor.hasTouchedCanvas)
        .inspector(isPresented: $showsInspector) {
            InspectorView(editor: editor, document: document)
                .inspectorColumnWidth(min: 240, ideal: 270, max: 360)
        }
        .toolbar {
            ToolbarItemGroup {
                Button { editor.orient(.rotateLeft) } label: { Label("Повернуть влево", systemImage: "rotate.left") }
                    .help("Повернуть влево — выделение или всё изображение")
                Button { editor.orient(.rotateRight) } label: { Label("Повернуть вправо", systemImage: "rotate.right") }
                    .help("Повернуть вправо — выделение или всё изображение")
                Menu {
                    Button("По горизонтали") { editor.orient(.flipHorizontal) }
                    Button("По вертикали") { editor.orient(.flipVertical) }
                } label: {
                    Label("Отразить", systemImage: "flip.horizontal")
                }
                .help("Отразить")
                Button { editor.crop() } label: { Label("Обрезать", systemImage: "crop") }
                    .help("Обрезать по выделению")
                    .disabled(document.selection.rect == nil)
                Button { editor.resizing = .image } label: { Label("Размер", systemImage: "arrow.up.left.and.arrow.down.right") }
                    .help("Размер изображения и холста")
            }
            ToolbarItem {
                Button { editor.removeBackground() } label: {
                    if editor.isRemovingBackground {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Удалить фон", systemImage: "wand.and.stars")
                    }
                }
                .help("Удалить фон с активного слоя")
                .disabled(editor.isRemovingBackground)
            }
            ToolbarItem {
                Button { showsInspector.toggle() } label: { Label("Инспектор", systemImage: "sidebar.trailing") }
                    .help("Показать или скрыть инспектор")
            }
        }
        .focusedSceneObject(editor)
        .sheet(item: $editor.resizing) { target in
            ResizeSheet(original: document.size, target: target, editor: editor)
        }
        .alert("Не получилось", isPresented: Binding(get: { editor.errorMessage != nil }, set: { if !$0 { editor.errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(editor.errorMessage ?? "")
        }
        .onAppear { document.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in document.undoManager = manager }
    }
}

/// The floating tool palette on the left of the canvas.
struct ToolPalette: View {
    @ObservedObject var editor: Editor
    @Namespace private var highlight

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Tool.groups.indices, id: \.self) { index in
                if index > 0 { separator }
                ForEach(Tool.groups[index]) { tool in
                    ToolButton(tool: tool, editor: editor, highlight: highlight)
                }
            }
            separator
            ColorPair(editor: editor).padding(.vertical, 4)
        }
        .padding(7)
        .glassPanel(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: editor.tool)
    }

    private var separator: some View {
        Capsule().fill(Color.primary.opacity(0.12)).frame(width: 22, height: 1).padding(.vertical, 4)
    }
}

struct ToolButton: View {
    let tool: Tool
    @ObservedObject var editor: Editor
    let highlight: Namespace.ID
    @State private var isHovering = false
    @State private var bounces = 0

    var body: some View {
        let isSelected = editor.tool == tool
        Button { editor.tool = tool } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: 15, weight: .medium))
                .symbolEffect(.bounce, value: bounces)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .frame(width: 38, height: 34)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.accentColor.gradient)
                            .shadow(color: Color.accentColor.opacity(0.45), radius: 6, y: 2)
                            .matchedGeometryEffect(id: "selection", in: highlight)
                    } else if isHovering {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.08))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .onChange(of: isSelected) { _, selected in if selected { bounces += 1 } }
        .help("\(tool.title) (\(tool.key.letter))")
        .accessibilityLabel(tool.title)
    }
}

/// Primary color over secondary; click either to choose it.
struct ColorPair: View {
    @ObservedObject var editor: Editor
    @State private var editsPrimary = false
    @State private var editsSecondary = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            well(editor.secondary)
                .offset(x: 13, y: 13)
                .onTapGesture { editsSecondary = true }
                .popover(isPresented: $editsSecondary, arrowEdge: .trailing) { chooser("Дополнительный цвет", $editor.secondary) }
            well(editor.primary)
                .onTapGesture { editsPrimary = true }
                .popover(isPresented: $editsPrimary, arrowEdge: .trailing) { chooser("Основной цвет", $editor.primary) }
        }
        .frame(width: 38, height: 38, alignment: .topLeading)
        .help("Основной и дополнительный цвета. X — поменять местами")
    }

    private func well(_ color: CGColor) -> some View {
        Circle()
            .fill(Color(cgColor: color))
            .frame(width: 25, height: 25)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .contentShape(Circle())
    }

    private func chooser(_ title: LocalizedStringKey, _ color: Binding<CGColor>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            ColorChooser(color: color)
        }
        .padding(16)
    }
}

/// Image size, selection size and zoom, floating under the canvas.
struct CanvasHUD: View {
    @ObservedObject var editor: Editor
    @ObservedObject var document: ImageDocument
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 12) {
            PointerLabel(pointer: editor.pointer)
            Text("\(Int(document.size.width)) × \(Int(document.size.height))")
            if let rect = document.selection.rect {
                Divider().frame(height: 14)
                Label("\(Int(rect.width)) × \(Int(rect.height))", systemImage: "rectangle.dashed")
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale))
            }
            Divider().frame(height: 14)
            HStack(spacing: 6) {
                Button { editor.canvas?.zoom(in: false) } label: { Image(systemName: "minus") }
                    .help("Уменьшить (⌘−)")
                Menu("\(Int((editor.zoom * 100).rounded()))%") {
                    Button("По размеру окна") { editor.canvas?.zoomToFit() }
                    Divider()
                    ForEach([25, 50, 100, 200, 400, 800], id: \.self) { percent in
                        Button("\(percent)%") { editor.canvas?.zoom(to: CGFloat(percent) / 100) }
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                Button { editor.canvas?.zoom(in: true) } label: { Image(systemName: "plus") }
                    .help("Увеличить (⌘+)")
            }
            .buttonStyle(.borderless)
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassPanel(Capsule())
        // Small glass picks light or dark from the pixels behind it and keeps that choice;
        // on a theme switch it would sample the canvas before it repaints, so start it fresh.
        .id(colorScheme)
        .animation(.snappy, value: document.selection.rect != nil)
    }
}

/// Shown on a new blank document until anything is done to it.
struct WelcomeCard: View {
    @ObservedObject var editor: Editor

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.tint)
                .symbolRenderingMode(.hierarchical)
            Text("Вставьте или откройте картинку")
                .font(.title3.weight(.semibold))
            Text("Скопируйте изображение и нажмите ⌘V, перетащите файл сюда — или просто начните рисовать.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { editor.paste() } label: { Label("Вставить", systemImage: "doc.on.clipboard") }
                    .prominentButton()
                Button { NSDocumentController.shared.openDocument(nil) } label: { Label("Открыть…", systemImage: "folder") }
                    .softButton()
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .padding(28)
        .frame(width: 360)
        .glassPanel(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

/// The pixel under the mouse, shown only while it is over the canvas.
struct PointerLabel: View {
    @ObservedObject var pointer: PointerTracker

    var body: some View {
        if let location = pointer.location {
            Label("\(Int(location.x)), \(Int(location.y))", systemImage: "scope")
                .frame(minWidth: 90, alignment: .leading)
            Divider().frame(height: 14)
        }
    }
}
