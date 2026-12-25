import Foundation

// Getting back to a route after leaving it. Only the iPhone app does this.

private let skip = 0.3 // metres of detour that a metre of the planned road is worth
private let nearEnd = 600.0 // metres from the end within which to go straight there
private let sample = 20.0 // metres
private let same = 20.0 // metres between a junction and where it was before
private let sameJunction = 40.0 // metres
private let firstStretch = 40.0 // metres that show which way a road sets off
private let turnedRound = 100.0 // degrees

/// Where along a route to go back to it from `point`, having left it at `s`: `past` metres beyond the nearest road, so
/// as to meet it going the right way.
public func rejoinPlace(_ path: Path, from point: Point, after s: Double, past: Double = 300) -> Double {
    var best = (cost: Double.infinity, at: s)
    for at in stride(from: s, through: path.length, by: sample) {
        let cost = distance(point, path.place(at: at).point) + skip * (at - s)
        if cost < best.cost { best = (cost, at) }
    }
    return best.at + past > path.length - nearEnd ? path.length : best.at + past
}

/// Whether a road goes on the way the car is facing, rather than send it back where it came from.
public func goesOn(_ points: [Point], facing heading: Double?) -> Bool {
    guard let heading, let first = points.first else { return true }
    let ahead = points.first { distance(first, $0) >= firstStretch } ?? points[points.count - 1]
    if distance(first, ahead) < 1 { return true }
    return abs(turnBetween(heading, PaceNotesCore.heading(first, ahead))) < turnedRound
}

/// The road back to a route and then the rest of it from `s`, with its corners, crests and turns. Nil if they do not
/// join up.
public func rejoin(_ route: Route, at s: Double, by leg: [RouteStep], _ points: [Point]) -> Route? {
    let rest = s < route.path.length ? [route.path.slice(from: s, to: route.path.length)] : []
    guard let path = Path(joinLegs([points] + rest)) else { return nil }
    let corners = findCorners(path)
    // Both end the same way, so what is on the old road is as far from the end as it was.
    let shift = path.length - route.path.length
    func isThere(_ note: some Note, _ at: Point) -> Bool {
        note.entry > s && note.entry + shift >= 0
            && distance(path.place(at: note.entry + shift).point, at) < same
    }

    let kept = route.turns.filter { $0.way != .finish && isThere($0, $0.at) }.map { old in
        var turn = old
        (turn.entry, turn.exit) = (old.entry + shift, old.exit + shift)
        let bends = route.corners.filter { old.corners.contains($0.id) }.map { $0.apex + shift }
        turn.corners = corners.filter { corner in bends.contains { corner.entry <= $0 && corner.exit >= $0 } }.map(\.id)
        return turn
    }
    let new = findTurns(path, corners, [leg]).filter { turn in
        turn.way == .finish || (turn.entry < s + shift && !kept.contains { abs($0.entry - turn.entry) < sameJunction })
    }
    var turns = (new + kept).sorted { $0.entry < $1.entry }
    for i in turns.indices { turns[i].id = "turn\(i + 1)" }

    let crests = route.crests.filter { isThere($0, $0.at) }.map { old in
        var crest = old
        crest.entry += shift
        return crest
    }
    return Route(name: route.name, kind: route.kind, path: path, corners: corners, crests: crests, turns: turns)
}
