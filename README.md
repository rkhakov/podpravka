<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Podpravka app icon">
</p>

<h1 align="center">Podpravka</h1>

<p align="center">
  A small, fast image editor for macOS for quick touch-ups.<br>
  Paste a picture, fix it, and copy it back out.
</p>

https://github.com/user-attachments/assets/67c879b8-95b9-4354-bd05-01958674b9ae

## What it is for

Most image edits are small. You crop a screenshot, circle a button, add a caption, or cut a product out of its background. Photoshop is too much for that, and Preview stops short of drawing and layers.

Podpravka sits in between. It is a native SwiftUI and AppKit app that opens a document window, takes a picture from the clipboard with ⌘V, and gives you the classic set of drawing tools with a few modern additions: layers, editable shapes, and one-click background removal. The name is Russian for "a quick touch-up".

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
    <img src="docs/screenshot-light.png" width="840" alt="Podpravka window with a rocket picture, a brush trail, a star, and a caption on separate layers">
  </picture>
</p>

## Features

**Drawing.** Pencil, brush, highlighter, spray, eraser, fill, and eyedropper, with a primary and a secondary color.

**Shapes.** Thirteen shapes, from lines and arrows to stars, hearts, and speech bubbles. A new shape stays editable until you press Return: drag it, resize it by its handles, or change its color and outline.

**Text.** Any installed font, in bold, italic, or underline.

**Selection.** Rectangle or freeform. Drag the handles to resize the selected pixels, and hold Shift to keep the proportions. Drag inside to move them.

**Image and canvas.** Crop to the selection, rotate, flip, and change the image size. Change the canvas size in a dialog, or drag the canvas edge. The edge snaps to the edge of what you drew and to the original size.

**Layers.** Add, duplicate, delete, reorder, merge, and flatten layers. Each layer has its own visibility and opacity. Draw each object on its own layer, and resizing it later leaves the picture underneath untouched.

**Background removal.** One click removes the background from the active layer. It runs on your Mac with Apple's Vision framework.

**Clipboard and files.** Paste with ⌘V, copy the selection back out, start a new document from the clipboard, or paste an image from a file. Podpravka opens and saves PNG, JPEG, HEIC, TIFF, and BMP. Saving merges the layers into one image. JPEG and BMP have no transparency, so transparent pixels are saved as white.

**Look and feel.** Liquid Glass panels on macOS 26, and a blurred material on macOS 14 and 15. Light, dark, or automatic appearance. A pixel grid appears at 800% zoom and above.

**Languages.** English and Russian. The app follows the language order in System Settings.

## Keyboard shortcuts

Tool keys work while the canvas has focus, in any keyboard layout.

| Tool | Key | | Command | Shortcut |
|---|---|---|---|---|
| Selection | M | | New from clipboard | ⌥⌘N |
| Pencil | P | | Deselect | ⌘D |
| Brush | B | | Crop to selection | ⌘K |
| Highlighter | H | | Rotate left / right | ⌘L / ⌘R |
| Spray | A | | Image size | ⌥⌘I |
| Eraser | E | | Canvas size | ⌥⌘C |
| Fill | G | | Remove background | ⌥⌘B |
| Eyedropper | I | | New layer | ⇧⌘N |
| Shapes | U | | Duplicate layer | ⌘J |
| Text | T | | Merge down / flatten | ⌘E / ⇧⌘E |
| Swap colors | X | | Zoom in / out | ⌘+ / ⌘− |
| Smaller / bigger size | [ / ] | | Actual size / fit window | ⌘0 / ⌘9 |
| Finish a shape | Return | | Pixel grid | ⌘' |
| Nudge a shape | Arrow keys | | Print | ⌘P |

## Install

Podpravka needs macOS 14 or later on a Mac with Apple silicon.

1. Download `Podpravka-<version>.dmg` from the [latest release](https://github.com/rkhakov/podpravka/releases/latest).
2. Open the disk image and drag Podpravka to Applications.
3. Open Podpravka. The app is not signed with an Apple Developer ID, so macOS blocks it the first time. Click Done, open System Settings → Privacy & Security, and click Open Anyway next to the message about Podpravka.

Instead of step 3, you can clear the quarantine flag in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Podpravka.app
```

## Build and run

To build Podpravka, you need Swift 6.2 or later from Xcode 26 or the Command Line Tools for Xcode 26. The full Xcode app is not required.

From the repository root, run:

```bash
./scripts/build-app.sh
open build/Podpravka.app
```

The script checks the translations, builds a release binary, makes the app icon, and writes `build/Podpravka.app`. The app is signed ad hoc and runs in the App Sandbox. [docs/app-store.md](docs/app-store.md) describes the Mac App Store build.

To release a version, publish a GitHub release whose tag is `v` followed by `CFBundleShortVersionString` from `Resources/Info.plist`, for example `v0.1`. The release workflow builds the app and attaches `Podpravka-<version>.dmg` to the release.

## Project layout

| Path | What it holds |
|---|---|
| `Sources/Podpravka/ImageDocument.swift` | The document: layers, selection, undo, reading and writing files |
| `Sources/Podpravka/Layer.swift`, `Bitmap.swift` | Pixel storage and drawing into layers |
| `Sources/Podpravka/CanvasView.swift` | The AppKit canvas: mouse and keyboard input, handles, and canvas edge resizing |
| `Sources/Podpravka/Editor.swift` | Tools, colors, shapes, text settings, and editor commands |
| `Sources/Podpravka/Geometry.swift` | Resize handles and shape outlines |
| `Sources/Podpravka/ContentView.swift`, `InspectorView.swift` | The window, tool palette, inspector, and status bar |
| `Sources/Podpravka/ImageExchange.swift` | Clipboard and background removal |
| `Sources/Podpravka/PodpravkaApp.swift`, `Settings.swift` | Menus and the Settings window |
| `Resources/en.lproj/` | English translations |
| `scripts/` | The build script, the icon generator, and the translation check |
| `.github/workflows/` | The CI build for pull requests and the release build |
| `promo/` | The code that made the promo video |

## Translations

Russian is the development language, so the Russian strings in the code are the keys. English lives in `Resources/en.lproj/Localizable.strings`. `scripts/check-localization.sh` runs on every build. It fails when a Russian string in the code has no English entry, or when an entry is no longer used.

## The promo video

The video, the music, and the rocket picture in it are all made by code in `promo/`, with no stock media:

- `make-picture.swift` draws the rocket scene.
- `make-music.swift` synthesizes the 120 BPM soundtrack.
- `make-video.swift` animates app screenshots into the final video with Core Graphics and AVFoundation.
- `winid.swift` prints the window IDs of open Podpravka windows, for `screencapture -l`.

The screenshots, the rendered video, and other working files are not in the repository. Each script's header says how to build and run it.

## Contributing

Bug reports and pull requests are welcome. Before you send a pull request, run `./scripts/build-app.sh`, which fails when a Russian string has no English translation, and `swift test`, which runs the unit tests in `Tests/PodpravkaTests`. CI runs both on every pull request.

## License

Podpravka is released under the [MIT License](LICENSE).
