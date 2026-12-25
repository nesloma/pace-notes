import Foundation

/// The drawing of a corner or a turn: arrive from the bottom at the ball, leave by the arrow.
/// Everything is in a 100 x 100 box, y down.
public struct Sign: Hashable, Sendable {
    public struct Spot: Hashable, Sendable {
        public var x, y: Double
    }

    public static let roadWidth = 11.0
    public static let ballRadius = 9.0

    public private(set) var road: [Spot]
    public private(set) var ball: Spot
    public private(set) var arrow: [Spot]
    /// Whether it leads off to the left.
    public var isLeft: Bool { (arrow.first?.x ?? 0) < ball.x }
    /// The roads not taken at a junction, each a line. Draw them fainter, below the road.
    public private(set) var others: [[Spot]] = []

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

    /// A junction, as on a road sign. A roundabout is drawn as the road really goes round it.
    public init(_ turn: Turn, on path: Path) {
        if turn.roundabout != nil {
            self.init(on: path, from: turn.entry, to: turn.exit)
            return
        }
        let side = turn.way.side == .left ? -1.0 : 1
        func road(_ degrees: Double, _ length: Double = 42) -> Spot {
            Spot(x: length * sin(rad(degrees)), y: -length * cos(rad(degrees)))
        }
        let (start, middle) = (Spot(x: 0, y: 42), Spot(x: 0, y: 0))
        let (way, others): ([Spot], [Double]) = switch turn.way {
        case .left, .right: ([road(side * 90)], [0, -side * 90])
        case .sharpLeft, .sharpRight: ([road(side * 135)], [0])
        case .bearLeft, .bearRight: ([road(side * 45)], [0])
        case .keepLeft, .keepRight: ([road(side * 25)], [-side * 25])
        case .exitLeft, .exitRight: ([road(side * 35)], [0])
        case .back: ([Spot(x: 7, y: -16), Spot(x: 20, y: -16), Spot(x: 27, y: 0), Spot(x: 27, y: 34)], [])
        case .straight, .exit, .finish: ([road(0)], [-90, 90])
        }
        self.init([start, middle] + way, others: others.map { [middle, road($0, 34)] })
    }

    /// The real road through a corner, turned so that the way in points up.
    public init(_ corner: Corner, on path: Path) {
        self.init(on: path, from: corner.entry, to: corner.exit)
    }

    private init(on path: Path, from entry: Double, to exit: Double) {
        let up = path.place(at: entry - 5).heading
        let points = path.slice(from: max(0, entry - 30), to: min(path.length, exit + 30))
        self.init(points.map { point in
            let metres = offset(points[0], point)
            let length = hypot(metres.x, metres.y)
            let angle = atan2(metres.x, metres.y) - rad(up)
            return Spot(x: length * sin(angle), y: -length * cos(angle))
        })
    }

    private init(_ points: [Spot], others: [[Spot]] = []) {
        let all = points + others.joined()
        let (left, right) = (all.map(\.x).min()!, all.map(\.x).max()!)
        let (top, bottom) = (all.map(\.y).min()!, all.map(\.y).max()!)
        let scale = 66 / max(right - left, bottom - top, 1)
        func fit(_ spot: Spot) -> Spot {
            Spot(x: 50 + (spot.x - (left + right) / 2) * scale, y: 50 + (spot.y - (top + bottom) / 2) * scale)
        }
        var fitted = points.map(fit)
        self.others = others.map { $0.map(fit) }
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

/// Short, since a Live Activity has 4 KB for everything: whole tenths, x and y by turns.
extension Sign: Codable {
    private enum Key: String, CodingKey { case road = "r", arrow = "a", others = "o" }

    public func encode(to encoder: Encoder) throws {
        func flat(_ spots: [Spot]) -> [Int] { spots.flatMap { [Int(($0.x * 10).rounded()), Int(($0.y * 10).rounded())] } }
        var box = encoder.container(keyedBy: Key.self)
        try box.encode(flat(road), forKey: .road)
        try box.encode(flat(arrow), forKey: .arrow)
        if !others.isEmpty { try box.encode(others.map(flat), forKey: .others) }
    }

    public init(from decoder: Decoder) throws {
        func spots(_ flat: [Int]) -> [Spot] {
            stride(from: 0, to: flat.count - 1, by: 2).map { Spot(x: Double(flat[$0]) / 10, y: Double(flat[$0 + 1]) / 10) }
        }
        let box = try decoder.container(keyedBy: Key.self)
        road = spots(try box.decode([Int].self, forKey: .road))
        arrow = spots(try box.decode([Int].self, forKey: .arrow))
        others = try box.decodeIfPresent([[Int]].self, forKey: .others)?.map(spots) ?? []
        guard let first = road.first else {
            throw DecodingError.dataCorruptedError(forKey: .road, in: box, debugDescription: "No road")
        }
        ball = first // the road starts at the ball
    }
}
