import AppKit
import SwiftUI
import Testing
@testable import Podpravka

private let W = RGBA.white, K = RGBA.black, R = RGBA.red, G = RGBA.green, B = RGBA.blue, C = RGBA.clear
private let a = RGBA(1, 1, 1), b = RGBA(2, 2, 2), c = RGBA(3, 3, 3), d = RGBA(4, 4, 4), e = RGBA(5, 5, 5), f = RGBA(6, 6, 6)

private func document(_ rows: [[RGBA]]) -> ImageDocument {
    ImageDocument(image: makeImage(rows))
}

/// Adds a layer above the active one and paints `rows` onto it.
private func addLayer(_ document: ImageDocument, _ rows: [[RGBA]]) {
    document.addLayer()
    document.paint(.init(image: makeImage(rows), alpha: 1, blend: .normal), in: document.bounds, name: "")
}

// MARK: Crop

@Test func cropKeepsTheSelectedPixels() {
    let doc = document([
        [W, W, W, W, W],
        [W, R, G, B, W],
        [W, K, R, G, W],
        [W, W, W, W, W],
    ])
    doc.selection = .area(Region(rect: CGRect(x: 1, y: 1, width: 3, height: 2)))
    doc.cropToSelection()
    #expect(doc.size == CGSize(width: 3, height: 2))
    #expect(pixels(doc.flattened()) == [
        [R, G, B],
        [K, R, G],
    ])
}

@Test func cropToASelectionPastTheEdgeKeepsOnlyThePicture() {
    let doc = document([
        [W, W, W],
        [W, W, R],
        [W, W, G],
    ])
    doc.selection = .area(Region(rect: CGRect(x: 2, y: 1, width: 10, height: 10)))
    doc.cropToSelection()
    #expect(doc.size == CGSize(width: 1, height: 2))
    #expect(pixels(doc.flattened()) == [[R], [G]])
}

// MARK: Rotate and flip

@Test(arguments: [
    (Orientation.rotateRight, [[d, a], [e, b], [f, c]]),
    (.rotateLeft, [[c, f], [b, e], [a, d]]),
    (.flipHorizontal, [[c, b, a], [f, e, d]]),
    (.flipVertical, [[d, e, f], [a, b, c]]),
])
func orientTurnsTheWholePicture(orientation: Orientation, expected: [[RGBA]]) {
    let doc = document([
        [a, b, c],
        [d, e, f],
    ])
    doc.orient(orientation)
    #expect(doc.size == CGSize(width: expected[0].count, height: expected.count))
    #expect(pixels(doc.flattened()) == expected)
}

@Test func rotatingLeftThenRightRestoresThePicture() {
    let original: [[RGBA]] = [
        [a, b, c],
        [d, e, f],
    ]
    let doc = document(original)
    doc.orient(.rotateLeft)
    doc.orient(.rotateRight)
    #expect(pixels(doc.flattened()) == original)
}

@Test(arguments: [
    [Orientation.rotateLeft, .rotateRight],
    [.rotateRight, .rotateLeft],
    [.rotateLeft, .rotateLeft, .rotateLeft, .rotateLeft],
])
func turningASelectionBackLeavesItInPlace(turns: [Orientation]) {
    let original = (0..<5).map { y in (0..<6).map { x in RGBA(x, y, 0) } }
    let doc = document(original)
    let rect = CGRect(x: 1, y: 1, width: 3, height: 2)
    doc.selection = .area(Region(rect: rect))
    for turn in turns { doc.orient(turn) }
    #expect(doc.selection.rect == rect)
    doc.deselect()
    #expect(pixels(doc.flattened()) == original)
}

// MARK: Canvas size

@Test func growingTheCanvasKeepsThePictureAtTheAnchor() {
    let doc = document([
        [R, G],
        [B, K],
    ])
    doc.resizeCanvas(to: CGSize(width: 4, height: 3), anchor: .bottomTrailing)
    #expect(pixels(doc.flattened()) == [
        [C, C, C, C],
        [C, C, R, G],
        [C, C, B, K],
    ])
}

// MARK: Layers

@Test func mergeDownKeepsHowTheLayersLook() {
    let doc = document([[W, W]])
    addLayer(doc, [[R, C]])
    doc.setActiveOpacity(0.5)
    let before = pixels(doc.flattened())

    doc.mergeDown()

    #expect(doc.layers.count == 1)
    #expect(isClose(pixels(doc.activeLayer.image), [[.pink, W]]))
    #expect(isClose(pixels(doc.flattened()), before))
}

@Test func mergeDownOntoATranslucentLayerKeepsHowTheLayersLook() {
    let doc = document([[W, W]])
    doc.setActiveOpacity(0.5)
    addLayer(doc, [[R, C]])
    doc.setActiveOpacity(0.5)

    doc.mergeDown()

    #expect(doc.layers.count == 1)
    // Red at half opacity over white at half opacity, and the white alone.
    #expect(isClose(pixels(doc.flattened()), [[RGBA(192, 64, 64, 192), RGBA(128, 128, 128, 128)]]))
}

@Test func mergingAHiddenLayerDownDropsIt() {
    let doc = document([[W, W]])
    addLayer(doc, [[R, R]])
    doc.setVisible(doc.activeLayer, false)

    doc.mergeDown()

    #expect(doc.layers.count == 1)
    #expect(pixels(doc.flattened()) == [[W, W]])
}

@Test func flattenKeepsTheVisibleResult() {
    let doc = document([[W, W]])
    addLayer(doc, [[B, B]])
    doc.setVisible(doc.activeLayer, false)
    addLayer(doc, [[R, C]])
    doc.setActiveOpacity(0.5)

    doc.flatten()

    #expect(doc.layers.count == 1)
    #expect(doc.activeLayer.isVisible && doc.activeLayer.opacity == 1)
    #expect(isClose(pixels(doc.activeLayer.image), [[.pink, W]]))
}

// MARK: Undo

@Test func undoAndRedoRestorePaintedPixels() {
    let doc = document([[W, W]])
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    doc.undoManager = undoManager

    undoManager.beginUndoGrouping()
    doc.paint(.init(image: makeImage([[R, C]]), alpha: 1, blend: .normal), in: doc.bounds, name: "")
    undoManager.endUndoGrouping()
    #expect(pixels(doc.flattened()) == [[R, W]])

    undoManager.undo()
    #expect(pixels(doc.flattened()) == [[W, W]])

    undoManager.redo()
    #expect(pixels(doc.flattened()) == [[R, W]])
}
