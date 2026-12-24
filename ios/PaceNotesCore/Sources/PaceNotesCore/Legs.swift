import Foundation

// Joining separately planned legs into one drive that never turns round.
//
// A leg ignores which way the car arrived, so it often starts back down the same
// road. Drawn there and back, a road is one line, but with different points left
// out each way. On a divided road the two ways are apart, as the legs of a real
// hairpin are, so there it matters where the car turns: at a join where the next
// leg sets off backwards, or where a dead end was just cut out, or before a long
// run back beside the way it came. A real hairpin must never be cut.

private let sameLine = 3.0 // metres between a road drawn one way and the other
private let divided = 30.0 // metres between the two sides of a divided road
private let turnZone = 50.0 // metres after turning round in which to expect one
private let turning = 1500.0 // metres driven to turn round: a turning circle, or once round a block
private let opposite = 150.0 // degrees
private let roundabout = 200.0 // metres round the largest; more is a road that climbs over itself
private let lap = 20.0 // metres round the smallest

// Only a divided road runs back this far this close: metres of road, metres apart.
// The hairpins of the Alps and the Moki Dugway come to 320 and 470 m.
private let dividedRun = (run: 400.0, apart: 40.0)
private let wideRun = (run: 600.0, apart: 120.0) // too far apart to cut and join up
private let turn = 100.0 // metres to turn round in
private let step = 20.0 // metres

/// The legs' points as one line without its U-turns. Empty if that cannot be done.
public func joinLegs(_ legs: [[Point]]) -> [Point] {
    var points = withoutReturns(legs, turnsRound: setsOffBackwards)
    while let parts = splitAtUTurn(points, dividedRun) {
        let shorter = withoutReturns(parts) { _, _ in true }
        if shorter.count >= points.count { return [] }
        points = shorter
    }
    if points.count < 2 || splitAtUTurn(points, wideRun) != nil { return [] }
    return withoutLaps(points)
}

/// Whether a leg starts the opposite way to the road so far.
private func setsOffBackwards(_ kept: [Point], _ leg: [Point]) -> Bool {
    guard let end = kept.last, let start = leg.first,
        let before = kept.suffix(20).last(where: { distance(end, $0) >= 5 }),
        let after = leg.first(where: { distance(start, $0) >= 5 })
    else { return false }
    return abs(turnBetween(heading(before, end), heading(start, after))) >= opposite
}

/// Follows the legs, taking back any road that is then driven the other way.
private func withoutReturns(_ legs: [[Point]], turnsRound: ([Point], [Point]) -> Bool) -> [Point] {
    var kept: [Point] = []
    for leg in legs {
        guard var last = leg.first else { continue }
        // Metres since the car turned round: at the start of this leg, or at the last cut.
        var since = !kept.isEmpty && turnsRound(kept, leg) ? 0 : Double.infinity
        for point in leg {
            var reach = since <= turnZone ? divided : sameLine
            var end = point
            since += distance(last, point)
            while let back = drivenBack(kept, last, point, reach) {
                kept.removeSubrange((back.from + 1)...)
                reach = divided
                since = 0
                if let to = back.to {
                    end = to
                    break
                }
            }
            last = point
            if kept.isEmpty || distance(kept[kept.count - 1], end) >= 0.5 { kept.append(end) }
        }
    }
    return kept
}

/// The latest stretch of `kept` that driving from `last` to `point` goes back
/// over: the index it starts from and, unless the car is past all of it, the
/// place on it that the car has come back to.
private func drivenBack(_ kept: [Point], _ last: Point, _ point: Point, _ reach: Double) -> (from: Int, to: Point?)? {
    var road = distance(last, point)
    if road < 0.5 { return nil }
    let compass = heading(last, point)
    for from in kept.indices.dropLast().reversed() {
        if road > turning { return nil }
        let a = kept[from]
        let b = kept[from + 1]
        road += distance(a, b)
        if abs(turnBetween(compass, heading(a, b))) < opposite { continue }
        let (t, foot, gap) = project(point, a, b)
        if t <= 0 && project(a, last, point).gap <= reach { return (from, nil) }
        if t > 0 && t < 1 && gap <= reach { return (from, foot) }
    }
    return nil
}

/// Cuts out going right round a roundabout, which is left where a dead end began at one.
private func withoutLaps(_ points: [Point]) -> [Point] {
    var kept: [Point] = []
    for point in points {
        var end = point
        if let last = kept.last {
            var road = distance(last, point)
            for from in kept.indices.dropLast().reversed() {
                if road > roundabout { break }
                let a = kept[from]
                let b = kept[from + 1]
                let (_, foot, gap) = project(point, a, b)
                let turn = abs(turnBetween(heading(last, point), heading(a, b)))
                if road >= lap && gap <= sameLine && turn <= 180 - opposite {
                    kept.removeSubrange((from + 1)...)
                    end = foot
                    break
                }
                road += distance(a, b)
            }
        }
        if kept.isEmpty || distance(kept[kept.count - 1], end) >= 0.5 { kept.append(end) }
    }
    return kept
}

/// Where a point lies along a line, 0 at `a` and 1 at `b`, the place on it nearest, and metres to that.
private func project(_ point: Point, _ a: Point, _ b: Point) -> (t: Double, foot: Point, gap: Double) {
    let line = offset(a, b)
    let to = offset(a, point)
    let t = (to.x * line.x + to.y * line.y) / (line.x * line.x + line.y * line.y)
    let near = clamp(t, 0, 1)
    let foot = Point(
        longitude: a.longitude + (b.longitude - a.longitude) * near,
        latitude: a.latitude + (b.latitude - a.latitude) * near)
    return (t, foot, hypot(to.x - line.x * near, to.y - line.y * near))
}

/// The line in two where it turns round and runs back beside itself, or nil.
private func splitAtUTurn(_ points: [Point], _ sides: (run: Double, apart: Double)) -> [[Point]]? {
    guard let path = Path(points) else { return nil }
    let run = sides.run
    for from in stride(from: 0, through: path.length - 2 * run, by: step) {
        for to in stride(from: from + 2 * run, through: from + 2 * run + turn, by: step)
        where runsBack(path, from, to, sides) {
            let i = sharpest(path, from + run - turn, to - run + turn)
            return [Array(path.points[...i]), Array(path.points[i...])]
        }
    }
    return nil
}

/// Whether the road on from `from` lies beside the road back from `to`.
private func runsBack(_ path: Path, _ from: Double, _ to: Double, _ sides: (run: Double, apart: Double)) -> Bool {
    // A ladder of hairpins folds up on itself; a divided road gets somewhere.
    if distance(path.place(at: from).point, path.place(at: from + sides.run).point) < sides.run / 2 { return false }
    return stride(from: 0, to: sides.run, by: turn).allSatisfy { along in
        let out = path.place(at: from + along)
        let back = path.place(at: to - along)
        return abs(turnBetween(out.heading, back.heading)) >= opposite && distance(out.point, back.point) <= sides.apart
    }
}

private func sharpest(_ path: Path, _ from: Double, _ to: Double) -> Int {
    var best = 1
    var most = -1.0
    for i in path.headings.indices.dropFirst() where path.s[i] >= from && path.s[i] <= to {
        let turn = abs(turnBetween(path.headings[i - 1], path.headings[i]))
        if turn > most { (best, most) = (i, turn) }
    }
    return best
}
