import AppKit

/// One of the eight grips around a selection or shape that resize it.
enum Handle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    var isCorner: Bool { [.topLeft, .topRight, .bottomRight, .bottomLeft].contains(self) }

    /// Position in y-down coordinates.
    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .top: CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    private var opposite: Handle {
        switch self {
        case .topLeft: .bottomRight
        case .top: .bottom
        case .topRight: .bottomLeft
        case .right: .left
        case .bottomRight: .topLeft
        case .bottom: .top
        case .bottomLeft: .topRight
        case .left: .right
        }
    }

    /// `rect` with this grip dragged to `point`, on whole pixels. With `keepsAspect`
    /// a corner scales both sides together around the opposite corner.
    func resize(_ rect: CGRect, to point: CGPoint, keepsAspect: Bool) -> CGRect {
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        switch self {
        case .topLeft, .left, .bottomLeft: minX = point.x
        case .topRight, .right, .bottomRight: maxX = point.x
        case .top, .bottom: break
        }
        switch self {
        case .topLeft, .top, .topRight: minY = point.y
        case .bottomLeft, .bottom, .bottomRight: maxY = point.y
        case .left, .right: break
        }
        var result = CGRect(x: min(minX, maxX), y: min(minY, maxY), width: abs(maxX - minX), height: abs(maxY - minY))
        if keepsAspect, isCorner, rect.width > 0, rect.height > 0 {
            let scale = max(result.width / rect.width, result.height / rect.height)
            let size = CGSize(width: rect.width * scale, height: rect.height * scale)
            let anchor = opposite.point(in: rect)
            result = CGRect(
                x: point.x < anchor.x ? anchor.x - size.width : anchor.x,
                y: point.y < anchor.y ? anchor.y - size.height : anchor.y,
                width: size.width, height: size.height
            )
        }
        return CGRect(
            x: result.minX.rounded(), y: result.minY.rounded(),
            width: max(1, result.width.rounded()), height: max(1, result.height.rounded())
        )
    }

    var cursor: NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition = switch self {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .right: .right
            case .bottomRight: .bottomRight
            case .bottom: .bottom
            case .bottomLeft: .bottomLeft
            case .left: .left
            }
            return .frameResize(position: position, directions: .all)
        }
        switch self {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        default: return .crosshair
        }
    }
}

extension ShapeKind {
    /// The outline from `a` to `b`: lines join the two points, other shapes fill their bounding box.
    func path(from a: CGPoint, to b: CGPoint, width: CGFloat) -> CGPath {
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        let path = CGMutablePath()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        func polygon(_ points: [CGPoint]) {
            path.addLines(between: points)
            path.closeSubpath()
        }
        /// Points around the ellipse in `rect`, starting at the top.
        func regular(_ count: Int, radius: (Int) -> CGFloat) -> [CGPoint] {
            (0..<count).map { i in
                let angle = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / CGFloat(count)
                return point(0.5 + radius(i) * cos(angle) / 2, 0.5 + radius(i) * sin(angle) / 2)
            }
        }

        switch self {
        case .line:
            path.move(to: a)
            path.addLine(to: b)
        case .arrow:
            path.move(to: a)
            path.addLine(to: b)
            let angle = atan2(b.y - a.y, b.x - a.x), head = max(12, width * 4)
            for side: CGFloat in [-1, 1] {
                let wing = angle + .pi + side * .pi / 6
                path.move(to: CGPoint(x: b.x + head * cos(wing), y: b.y + head * sin(wing)))
                path.addLine(to: b)
            }
        case .rectangle:
            path.addRect(rect)
        case .roundedRectangle:
            let radius = min(rect.width, rect.height) * 0.2
            path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
        case .ellipse:
            path.addEllipse(in: rect)
        case .triangle:
            polygon([point(0.5, 0), point(1, 1), point(0, 1)])
        case .rightTriangle:
            polygon([point(0, 0), point(1, 1), point(0, 1)])
        case .diamond:
            polygon([point(0.5, 0), point(1, 0.5), point(0.5, 1), point(0, 0.5)])
        case .pentagon:
            polygon(regular(5) { _ in 1 })
        case .hexagon:
            polygon(regular(6) { _ in 1 })
        case .star:
            polygon(regular(10) { $0.isMultiple(of: 2) ? 1 : 0.4 })
        case .heart:
            path.move(to: point(0.5, 1))
            path.addCurve(to: point(0, 0.3), control1: point(0.15, 0.75), control2: point(0, 0.55))
            path.addCurve(to: point(0.27, 0), control1: point(0, 0.1), control2: point(0.15, 0))
            path.addCurve(to: point(0.5, 0.22), control1: point(0.4, 0), control2: point(0.5, 0.1))
            path.addCurve(to: point(0.73, 0), control1: point(0.5, 0.1), control2: point(0.6, 0))
            path.addCurve(to: point(1, 0.3), control1: point(0.85, 0), control2: point(1, 0.1))
            path.addCurve(to: point(0.5, 1), control1: point(1, 0.55), control2: point(0.85, 0.75))
            path.closeSubpath()
        case .bubble:
            // A rounded box with a tail at the bottom left.
            let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.78)
            let radius = min(rect.width * 0.2, body.height * 0.3)
            path.move(to: CGPoint(x: body.minX + radius, y: body.minY))
            path.addArc(tangent1End: CGPoint(x: body.maxX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.maxY), radius: radius)
            path.addArc(tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.maxY), radius: radius)
            path.addLine(to: CGPoint(x: body.minX + rect.width * 0.45, y: body.maxY))
            path.addLine(to: point(0.18, 1))
            path.addLine(to: CGPoint(x: body.minX + rect.width * 0.25, y: body.maxY))
            path.addArc(tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.minY), radius: radius)
            path.addArc(tangent1End: CGPoint(x: body.minX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.minY), radius: radius)
            path.closeSubpath()
        }
        return path
    }
}
