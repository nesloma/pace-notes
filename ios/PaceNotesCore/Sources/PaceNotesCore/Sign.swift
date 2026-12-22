import Foundation

/// The drawing of a corner: arrive from the bottom at the ball, leave by the arrow.
/// Everything is in a 100 x 100 box, y down.
public struct Sign: Equatable, Sendable {
    public struct Spot: Equatable, Sendable {
        public var x, y: Double
    }

    public static let roadWidth = 11.0
    public static let ballRadius = 9.0

    public private(set) var road: [Spot]
    public private(set) var ball: Spot
    public private(set) var arrow: [Spot]

    public init(_ corner: Corner) {
        let side = corner.dir == .left ? -1.0 : 1
        let degrees, radius, leadOut: Double
        switch corner.shape {
        case .hairpin: (degrees, radius, leadOut) = (clamp(corner.angle, 165, 205), 15, 40)
        case .square: (degrees, radius, leadOut) = (90, 5, 44)
        case nil:
            (degrees, radius, leadOut) =
                (clamp(corner.angle, 22, 215), 12 + 6 * Double(corner.grade) + (corner.long ? 10 : 0), 44)
        }
        let turn = rad(degrees)
        let steps = max(6, Int((degrees / 6).rounded(.up)))
        var points = [Spot(x: 0, y: 42)]
        for i in 0...steps {
            let t = turn * Double(i) / Double(steps)
            points.append(Spot(x: side * radius * (1 - cos(t)), y: -radius * sin(t)))
        }
        let last = points[points.count - 1]
        points.append(Spot(x: last.x + side * sin(turn) * leadOut, y: last.y - cos(turn) * leadOut))
        self.init(points)
    }

    /// The real road through a corner, turned so that the way in points up.
    public init(_ corner: Corner, on path: Path) {
        let up = path.place(at: corner.entry - 5).heading
        let points = path.slice(from: max(0, corner.entry - 30), to: min(path.length, corner.exit + 30))
        self.init(points.map { point in
            let metres = offset(points[0], point)
            let length = hypot(metres.x, metres.y)
            let angle = atan2(metres.x, metres.y) - rad(up)
            return Spot(x: length * sin(angle), y: -length * cos(angle))
        })
    }

    private init(_ points: [Spot]) {
        let (left, right) = (points.map(\.x).min()!, points.map(\.x).max()!)
        let (top, bottom) = (points.map(\.y).min()!, points.map(\.y).max()!)
        let scale = 66 / max(right - left, bottom - top, 1)
        var fitted = points.map {
            Spot(x: 50 + ($0.x - (left + right) / 2) * scale, y: 50 + ($0.y - (top + bottom) / 2) * scale)
        }
        let end = fitted[fitted.count - 1]
        let before = fitted.last { hypot($0.x - end.x, $0.y - end.y) > 6 } ?? fitted[0]
        let a = atan2(end.y - before.y, end.x - before.x)
        func at(_ forward: Double, _ across: Double) -> Spot {
            Spot(x: end.x + forward * cos(a) - across * sin(a), y: end.y + forward * sin(a) + across * cos(a))
        }
        ball = fitted[0]
        arrow = [at(12, 0), at(-10, 16), at(-10, -16)]
        fitted[fitted.count - 1] = at(-6, 0)
        road = fitted
    }
}
