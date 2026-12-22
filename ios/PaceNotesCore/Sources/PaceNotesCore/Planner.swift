import Foundation

// Choosing roads by their shape. Everything here describes map geometry only;
// it says nothing about how safe, how fast or how good a road is.

private let curvy = 400.0 // useful degrees of turn per km that score 63 out of 100
private let junctionWeight = 0.1 // how much a street-corner turn counts

private let sample = 10.0 // metres between the places compared for retracing
private let sameRoad = 5.0 // metres sideways within which two passes share a road
private let parallel = cos(rad(25))
private let minGap = 60.0 // metres of driving before the same place counts again

private let maxDetour = 1.35 // times the shortest route
private let maxRouteRetraced = 0.25

// Road length compared with the circle it follows. Lower than a routing service with
// through-points needs, because trimming the spurs from joined legs shortens the loop.
private let roadWinding = 1.1
private let minLoop = 0.6 // times the length asked for
public let maxLoop = 1.5
private let maxLoopRetraced = 0.4

/// How much bending the route has per km, from 0 (straight) towards 100.
public func curviness(_ route: Route) -> Int {
    guard route.path.length > 0 else { return 0 }
    var turn = 0.0
    for corner in route.corners {
        // A full switchback is the most one corner can offer: no credit for ramps that spiral.
        turn += min(corner.angle, 180) * (isJunctionLike(corner) ? junctionWeight : 1)
    }
    let turnPerKm = turn / (route.path.length / 1000)
    return Int((100 * (1 - exp(-turnPerKm / curvy))).rounded())
}

/// Turning from one street into another, or turning round, rather than a bend in a road.
private func isJunctionLike(_ corner: Corner) -> Bool {
    if corner.shape == .hairpin { return corner.radius < 6 }
    return corner.radius < 18 && corner.exit - corner.entry < 30
}

/// Fraction of the path, 0 to 1, on road the path also uses at another time, in
/// either direction. Both passes count, so a pure out-and-back is close to 1.
public func retraced(_ path: Path) -> Double {
    struct Cell: Hashable { var column: Int, row: Int }
    let samples = samplePath(path)
    let size = sample + sameRoad
    func cell(_ a: Sample) -> Cell {
        Cell(column: Int((a.x / size).rounded(.down)), row: Int((a.y / size).rounded(.down)))
    }
    let grid = Dictionary(grouping: samples, by: cell)
    let repeated = samples.filter { a in
        let home = cell(a)
        return (home.column - 1...home.column + 1).contains { column in
            (home.row - 1...home.row + 1).contains { row in
                grid[Cell(column: column, row: row)]?.contains { isSameRoad(a, $0) } ?? false
            }
        }
    }
    return Double(repeated.count) / Double(samples.count)
}

private struct Sample { var s, x, y, east, north: Double }

private func isSameRoad(_ a: Sample, _ b: Sample) -> Bool {
    if abs(a.s - b.s) < minGap { return false }
    if abs(a.east * b.east + a.north * b.north) < parallel { return false }
    let dx = b.x - a.x
    let dy = b.y - a.y
    return abs(dx * a.north - dy * a.east) <= sameRoad && abs(dx * a.east + dy * a.north) <= sample
}

/// Evenly spaced places along the path, on a flat map in metres, with unit directions.
private func samplePath(_ path: Path) -> [Sample] {
    let origin = path.points[0]
    let metresPerDegree = rad(earthRadius)
    let squeeze = cos(rad(origin.latitude))
    func project(_ point: Point) -> (x: Double, y: Double) {
        (turnBetween(origin.longitude, point.longitude) * squeeze * metresPerDegree,
         (point.latitude - origin.latitude) * metresPerDegree)
    }
    var samples: [Sample] = []
    var next = min(sample, path.length) / 2
    for i in 0..<path.points.count - 1 where next < path.s[i + 1] {
        let a = project(path.points[i])
        let b = project(path.points[i + 1])
        let span = hypot(b.x - a.x, b.y - a.y)
        while next < path.s[i + 1] {
            let t = (next - path.s[i]) / (path.s[i + 1] - path.s[i])
            samples.append(Sample(
                s: next, x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t,
                east: (b.x - a.x) / span, north: (b.y - a.y) / span))
            next += sample
        }
    }
    return samples
}

/// Index of the route to offer first. Routes arrive in the provider's order of preference.
public func pickRoute(_ routes: [Route], preferWinding: Bool) -> Int {
    guard preferWinding, let shortest = routes.map(\.path.length).min() else { return 0 }
    var best = 0
    var bestScore = -1
    for (i, route) in routes.enumerated() where route.path.length <= shortest * maxDetour {
        let score = curviness(route)
        if score <= bestScore || retraced(route.path) > maxRouteRetraced { continue }
        best = i
        bestScore = score
    }
    return best
}

/// Three places to drive through, in order, on the way round a loop of about
/// `length` metres that leaves from and returns to `start`. The loop lies
/// towards compass `bearing`.
public func loopWaypoints(_ start: Point, length: Double, bearing: Double) -> [Point] {
    let radius = length / roadWinding / (2 * .pi)
    let centre = travel(start, bearing, radius)
    // Seen from the centre, the start lies at bearing + 180.
    return [270.0, 0, 90].map { travel(centre, bearing + $0, radius) }
}

/// The same drive without its there-and-back detours. A waypoint often lands
/// down a dead end, and the route goes in, turns round and comes out again.
/// Leaves fewer than two points if there was nothing else to the drive.
public func trimSpurs(_ points: [Point]) -> [Point] {
    var kept: [Point] = []
    for point in points {
        if let last = kept.last, distance(last, point) < 0.5 { continue }
        if kept.count > 1, distance(kept[kept.count - 2], point) < 0.5 {
            kept.removeLast()
        } else {
            kept.append(point)
        }
    }
    return kept
}

/// Indices of the loops worth offering, best first.
public func rankLoops(_ routes: [Route], targetLength: Double) -> [Int] {
    var ranked: [(index: Int, score: Double)] = []
    for (index, route) in routes.enumerated() {
        let ratio = route.path.length / targetLength
        guard ratio >= minLoop && ratio <= maxLoop else { continue }
        let repeated = retraced(route.path)
        if repeated > maxLoopRetraced { continue }
        ranked.append((index, Double(curviness(route)) - 60 * abs(log(ratio)) - 80 * repeated))
    }
    return ranked.sorted { ($1.score, $0.index) < ($0.score, $1.index) }.map(\.index)
}
