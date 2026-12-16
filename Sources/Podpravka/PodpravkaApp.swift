import SwiftUI

@main
struct PodpravkaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        DocumentGroup(newDocument: { ImageDocument() }) { file in
            ContentView(document: file.document)
        }
        .defaultSize(width: 1200, height: 800)
        .commands { EditorCommands() }

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Start with a blank canvas, like Paint, rather than an Open panel.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
        let saved = UserDefaults.standard.string(forKey: Appearance.storageKey)
        (saved.flatMap(Appearance.init(rawValue:)) ?? .system).apply()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }
}

struct EditorCommands: Commands {
    @FocusedObject private var editor: Editor?

    var body: some Commands {
        CommandGroup(after: .newItem) {
            NewFromClipboardButton()
        }
        CommandGroup(replacing: .printItem) {
            Button("Напечатать…") { editor?.print() }
                .keyboardShortcut("p")
                .disabled(editor == nil)
        }
        CommandGroup(after: .pasteboard) {
            Button("Вставить из файла…") { editor?.pasteFromFile() }
                .disabled(editor == nil)
            Button("Снять выделение") { editor?.document.deselect() }
                .keyboardShortcut("d")
                .disabled(editor?.document.selection.rect == nil)
        }
        CommandGroup(before: .toolbar) {
            Group {
                Button("Увеличить") { editor?.canvas?.zoom(in: true) }
                    .keyboardShortcut("+")
                Button("Уменьшить") { editor?.canvas?.zoom(in: false) }
                    .keyboardShortcut("-")
                Button("Реальный размер") { editor?.canvas?.zoom(to: 1) }
                    .keyboardShortcut("0")
                Button("По размеру окна") { editor?.canvas?.zoomToFit() }
                    .keyboardShortcut("9")
                Toggle("Пиксельная сетка", isOn: Binding(
                    get: { editor?.showsPixelGrid ?? false },
                    set: { editor?.showsPixelGrid = $0 }
                ))
                .keyboardShortcut("'")
            }
            .disabled(editor == nil)
            Divider()
        }
        CommandMenu("Изображение") {
            Group {
                Button("Обрезать по выделению") { editor?.crop() }
                    .keyboardShortcut("k")
                    .disabled(editor?.document.selection.rect == nil)
                Divider()
                Button("Повернуть влево") { editor?.orient(.rotateLeft) }
                    .keyboardShortcut("l")
                Button("Повернуть вправо") { editor?.orient(.rotateRight) }
                    .keyboardShortcut("r")
                Button("Отразить по горизонтали") { editor?.orient(.flipHorizontal) }
                Button("Отразить по вертикали") { editor?.orient(.flipVertical) }
                Divider()
                Button("Размер изображения…") { editor?.resizing = .image }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                Button("Размер холста…") { editor?.resizing = .canvas }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                Divider()
                Button("Удалить фон") { editor?.removeBackground() }
                    .keyboardShortcut("b", modifiers: [.command, .option])
                    .disabled(editor?.isRemovingBackground == true)
            }
            .disabled(editor == nil)
        }
        CommandMenu("Слой") {
            Group {
                Button("Новый слой") { editor?.document.addLayer() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Дублировать слой") { editor?.document.duplicateLayer() }
                    .keyboardShortcut("j")
                Button("Удалить слой") { editor?.document.deleteLayer() }
                    .disabled((editor?.document.layers.count ?? 0) < 2)
                Divider()
                Button("Объединить с нижним") { editor?.document.mergeDown() }
                    .keyboardShortcut("e")
                    .disabled(editor?.document.activeIndex == 0)
                Button("Свести слои") { editor?.document.flatten() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled((editor?.document.layers.count ?? 0) < 2)
            }
            .disabled(editor == nil)
        }
    }
}

struct NewFromClipboardButton: View {
    @Environment(\.newDocument) private var newDocument

    var body: some View {
        Button("Новый из буфера обмена") {
            guard let image = Clipboard.image() else { return NSSound.beep() }
            newDocument { ImageDocument(image: image) }
        }
        .keyboardShortcut("n", modifiers: [.command, .option])
    }
}
