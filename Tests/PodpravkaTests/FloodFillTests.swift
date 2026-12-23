import Testing
@testable import Podpravka

private let W = RGBA.white, K = RGBA.black, R = RGBA.red

/// A white picture with a closed black square outline in the middle.
private let outlined: [[RGBA]] = [
    [W, W, W, W, W, W, W],
    [W, K, K, K, K, K, W],
    [W, K, W, W, W, K, W],
    [W, K, W, W, W, K, W],
    [W, K, W, W, W, K, W],
    [W, K, K, K, K, K, W],
    [W, W, W, W, W, W, W],
]

@Test func fillInsideAnOutlineStopsAtTheOutline() {
    let layer = Layer(name: "", image: makeImage(outlined))
    layer.floodFill(x: 3, y: 3, color: RGBA.red.cgColor, tolerance: 0)
    #expect(pixels(layer.image) == [
        [W, W, W, W, W, W, W],
        [W, K, K, K, K, K, W],
        [W, K, R, R, R, K, W],
        [W, K, R, R, R, K, W],
        [W, K, R, R, R, K, W],
        [W, K, K, K, K, K, W],
        [W, W, W, W, W, W, W],
    ])
}

@Test func fillOutsideAnOutlineGoesAllAroundItButNotIn() {
    let layer = Layer(name: "", image: makeImage(outlined))
    layer.floodFill(x: 0, y: 0, color: RGBA.red.cgColor, tolerance: 0)
    #expect(pixels(layer.image) == [
        [R, R, R, R, R, R, R],
        [R, K, K, K, K, K, R],
        [R, K, W, W, W, K, R],
        [R, K, W, W, W, K, R],
        [R, K, W, W, W, K, R],
        [R, K, K, K, K, K, R],
        [R, R, R, R, R, R, R],
    ])
}

@Test func toleranceDecidesWhetherANearColorIsFilled() {
    let near = RGBA(250, 250, 250)
    let picture = makeImage([[W, near, W]])

    let strict = Layer(name: "", image: picture)
    strict.floodFill(x: 0, y: 0, color: RGBA.red.cgColor, tolerance: 0)
    #expect(pixels(strict.image) == [[R, near, W]])

    let loose = Layer(name: "", image: picture)
    loose.floodFill(x: 0, y: 0, color: RGBA.red.cgColor, tolerance: 5)
    #expect(pixels(loose.image) == [[R, R, R]])
}
