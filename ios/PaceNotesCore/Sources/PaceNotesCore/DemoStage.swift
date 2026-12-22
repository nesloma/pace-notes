import Foundation

private let arcSpacing = 9.0 // metres between drawn points in a bend

private enum Piece { case straight(Double), left(Double, Double), right(Double, Double) }

/// An invented mountain road. Bends are (radius, degrees).
private let stage: [Piece] = [
    .straight(190),
    .right(170, 40), // easy opener
    .straight(110),
    .left(65, 65),
    .straight(70),
    .right(42, 65), // S-bend
    .left(42, 75),
    .right(60, 50),
    .straight(280),
    .left(14, 90), // square
    .straight(130),
    .right(13, 178), // hairpins, legs close together
    .straight(120),
    .left(12, 178),
    .straight(130),
    .right(14, 172),
    .straight(100),
    .left(115, 45), // tightens
    .left(38, 65),
    .straight(120),
    .right(32, 65), // opens
    .right(115, 45),
    .straight(140),
    .left(190, 80), // long sweeper
    .straight(460), // flat out
    .right(24, 80),
    .straight(60),
    .left(75, 55),
    .right(100, 60),
    .straight(150),
    .right(45, 100),
    .straight(90),
    .left(30, 55), // S-bend
    .right(30, 60),
    .straight(260),
]

/// The built-in demo road, drawn the way maps draw roads.
public func demoPoints() -> [Point] {
    var compass = 20.0
    var points = [Point(longitude: -121.06, latitude: 39.22)]
    func bend(_ radius: Double, _ degrees: Double) {
        let turn = abs(rad(degrees))
        let pieces = max(2, (radius * turn / arcSpacing).rounded())
        let chord = 2 * radius * sin(turn / pieces / 2)
        for _ in 0..<Int(pieces) {
            compass += degrees / pieces / 2
            points.append(travel(points[points.count - 1], compass, chord))
            compass += degrees / pieces / 2
        }
    }
    for piece in stage {
        switch piece {
        case .straight(let metres): points.append(travel(points[points.count - 1], compass, metres))
        case .left(let radius, let degrees): bend(radius, -degrees)
        case .right(let radius, let degrees): bend(radius, degrees)
        }
    }
    return points
}
