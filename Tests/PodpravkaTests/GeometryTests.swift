import CoreGraphics
import Testing
@testable import Podpravka

@Test(arguments: [
    // An edge grip moves only its own side.
    (Handle.right, CGRect(x: 10, y: 10, width: 20, height: 10), CGPoint(x: 50, y: 99), false, CGRect(x: 10, y: 10, width: 40, height: 10)),
    (.top, CGRect(x: 10, y: 10, width: 20, height: 10), CGPoint(x: 99, y: 4), false, CGRect(x: 10, y: 4, width: 20, height: 16)),
    // Dragging a corner past the opposite one flips the rectangle instead of making it negative.
    (.topLeft, CGRect(x: 10, y: 10, width: 20, height: 10), CGPoint(x: 40, y: 30), false, CGRect(x: 30, y: 20, width: 10, height: 10)),
    // Coordinates land on whole pixels, and the rectangle never collapses below one pixel.
    (.bottomRight, CGRect(x: 0, y: 0, width: 10, height: 10), CGPoint(x: 12.6, y: 0.2), false, CGRect(x: 0, y: 0, width: 13, height: 1)),
    // With the aspect kept, the larger stretch wins and the opposite corner stays put.
    (.bottomRight, CGRect(x: 0, y: 0, width: 40, height: 20), CGPoint(x: 100, y: 30), true, CGRect(x: 0, y: 0, width: 100, height: 50)),
    (.topLeft, CGRect(x: 0, y: 0, width: 40, height: 20), CGPoint(x: -40, y: 10), true, CGRect(x: -40, y: -20, width: 80, height: 40)),
])
func handleResizesTheRectangle(handle: Handle, rect: CGRect, point: CGPoint, keepsAspect: Bool, expected: CGRect) {
    #expect(handle.resize(rect, to: point, keepsAspect: keepsAspect) == expected)
}

@Test(arguments: ShapeKind.allCases.filter { !$0.isLine })
func shapeFillsTheDraggedBoxWhicheverWayItIsDragged(kind: ShapeKind) {
    let box = CGRect(x: 10, y: 10, width: 40, height: 30)
    let corners = [(box.origin, CGPoint(x: box.maxX, y: box.maxY)), (CGPoint(x: box.maxX, y: box.maxY), box.origin)]
    for (from, to) in corners {
        let bounds = kind.path(from: from, to: to, width: 2).boundingBoxOfPath
        #expect(box.insetBy(dx: -0.001, dy: -0.001).contains(bounds), "\(kind) spills out of its box: \(bounds)")
        #expect(bounds.width > box.width * 0.8 && bounds.height > box.height * 0.8, "\(kind) does not fill its box: \(bounds)")
    }
}
