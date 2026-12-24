import Foundation

// Turns: the junctions where a driver has to be told the way, from the written
// directions that come with a route. Directions are optional: without them there
// are no turns and everything else works as before.
//
// Each step of the directions is a stretch of road and what to do at the end of it.
// On a loop, planned as separate legs with the U-turns cut out, the route may come to
// that junction another way than the leg did, or leave it by another road. Then the
// road's own shape says which way to turn.

private let atJunction = 12.0 // metres between where the directions and the route have a junction
private let leg = 15.0 // metres either side of a junction that show how the road goes into and out of it
private let sameWay = 45.0 // degrees
private let beside = 12.0 // metres from a junction to a corner that is part of it
private let crossing = 60.0 // metres of a corner that lies within a junction
private let gentle = 45.0 // degrees; where the road forks, a corner of more than this has a note of its own
private let ring = 130.0 // metres before its exit in which a roundabout begins
private let gap = 30.0 // metres between the corners of a roundabout
private let ramp = 30.0 // metres of a slip road that show to which side it leaves...
private let toASide = 5.0 // ...and degrees that it must turn there to be sure
private let straight = 25.0 // degrees, for what is not a turn...
private let bear = 55.0 // ...and what is only bearing left or right...
private let sharp = 140.0 // ...and what is a sharp turn

private let numbers = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"]

/// A stretch of road, and what to do at the end of it.
public struct RouteStep: Codable, Equatable, Sendable {
    public var text: String
    public var points: [Point]

    public init(text: String, points: [Point]) {
        self.text = text
        self.points = points
    }
}

/// What written directions say to do.
struct Told: Codable, Equatable {
    var way: Way?
    /// The exit to take, 0 if it is not numbered.
    var roundabout: Int?
    var road: String?
}

/// `legs` is, for each separately planned part of the route, its steps in order.
public func findTurns(_ path: Path, _ corners: [Corner], _ legs: [[RouteStep]]) -> [Turn] {
    var turns: [Found] = []
    var last = (s: 0.0, along: 0.0) // where the route and the directions were last seen to agree
    for junction in junctions(legs) {
        let expected = last.s + junction.along - last.along
        let places = path.places(near: junction.at, reach: atJunction).map(\.s)
            .filter { $0 >= last.s - 1 }
            .enumerated().sorted { (abs($0.1 - expected), $0.0) < (abs($1.1 - expected), $1.0) }.map(\.1)
        let named = places.first {
            abs(turnBetween(heading(junction.at, junction.to), path.wayOn($0))) <= sameWay
        }
        if let named { last = (named, junction.along) }
        guard let s = named ?? places.first else { continue }

        let isAsPlanned = named != nil && junction.from.map {
            abs(turnBetween(heading($0, junction.at), path.wayIn(s))) <= sameWay
        } == true
        let told = named == nil ? nil : readDirection(junction.text)
        guard var turn = turnAt(path, corners, s, told, isAsPlanned) else { continue }
        // Off the directions, only a real corner is sure to be a turn.
        if named == nil && (turn.corners.isEmpty || [.bearLeft, .bearRight].contains(turn.way)) { continue }

        // Two steps for one bend, as across a divided road: one turn, onto the road it ends on.
        if let same = turns.firstIndex(where: { other in turn.corners.contains { other.corners.contains($0) } }) {
            turns[same].road = turn.road ?? turns[same].road
            continue
        }
        if let fork = turn.fork, turns.contains(where: { $0.corners.contains(fork) }) { turn.entry = s }
        turn.exit = max(turn.entry, turn.exit)
        turns.append(turn)
    }
    turns.sort { ($0.entry, $0.exit) < ($1.entry, $1.exit) }
    turns.append(Found(way: .finish, entry: path.length, exit: path.length, corners: []))
    return turns.enumerated().map { i, found in
        let place = path.place(at: found.entry)
        return Turn(
            id: "turn\(i + 1)", way: found.way, roundabout: found.roundabout, road: found.road,
            entry: found.entry, exit: found.exit, at: place.point, heading: place.heading.rounded(),
            corners: found.corners)
    }
}

private struct Found {
    var way: Way
    var roundabout: Int?
    var road: String?
    var entry: Double
    var exit: Double
    var corners: [String]
    /// The corner that comes after the road forks.
    var fork: String?
}

private struct Junction {
    var text: String
    var at: Point
    /// The road out of it, and into it.
    var to: Point
    var from: Point?
    /// Metres of directions up to it.
    var along: Double
}

private func junctions(_ legs: [[RouteStep]]) -> [Junction] {
    var found: [Junction] = []
    var along = 0.0
    for steps in legs {
        let line = steps.flatMap(\.points)
        var end = -1
        for (i, step) in steps.enumerated() {
            for _ in step.points {
                end += 1
                if end > 0 { along += distance(line[end - 1], line[end]) }
            }
            // The last step of a leg ends where the leg does, not at a junction.
            if end < 0 || i == steps.count - 1 || isNoTurn(step.text) { continue }
            let at = line[end]
            func isAway(_ point: Point) -> Bool { distance(point, at) >= leg / 2 }
            guard let to = line[(end + 1)...].first(where: isAway) else { continue }
            found.append(Junction(text: step.text, at: at, to: to, from: line[..<end].last(where: isAway), along: along))
        }
    }
    return found
}

/// The turn at `s`, or nil if the road just goes on. `told` is what the directions say, if they are for this road.
private func turnAt(_ path: Path, _ corners: [Corner], _ s: Double, _ told: Told?, _ isAsPlanned: Bool) -> Found? {
    let isRound = told?.roundabout != nil
    let round = isRound ? ringCorners(corners, s) : []
    let single = isRound ? nil : corners.first { isAt($0, s) && $0.exit - $0.entry <= crossing }
    let bend = turnBetween(path.wayIn(round.first?.entry ?? single?.entry ?? s), path.wayOn(single?.exit ?? s))
    let said = isAsPlanned || s < leg ? told?.way : nil
    var way = said ?? wayFor(bend)
    if way == .straight && !isRound && said == nil { return nil }
    if way == .exit {
        let turn = turnBetween(path.wayIn(s, ramp), path.wayOn(s, ramp))
        if abs(turn) >= toASide { way = turn < 0 ? .exitLeft : .exitRight }
    }
    let own = isRound ? round : junctionCorners(corners, s, way)
    // Where the road forks, first the fork and then its corner.
    let fork = own.isEmpty ? corners.first { isAt($0, s) && $0.dir == way.side } : nil
    return Found(
        way: way, roundabout: isRound ? (isAsPlanned ? told?.roundabout : 0) : nil, road: told?.road,
        entry: fork.map { max(0, min(s, $0.entry) - 1) } ?? own.reduce(s) { min($0, $1.entry) },
        exit: fork == nil ? own.reduce(s) { max($0, $1.exit) } : 0,
        corners: own.map(\.id), fork: fork?.id)
}

/// What English directions say to do, or nil.
func readDirection(_ text: String) -> Told? {
    let lower = text.lowercased()
    let words = lower.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    let has = { (word: String) in words.contains(word) }
    let road = text.range(of: " onto ").map { onto -> String in
        let rest = text[onto.upperBound...]
        let ends = [",", " toward "].compactMap { rest.range(of: $0)?.lowerBound }
        return String(rest[..<(ends.min() ?? rest.endIndex)])
    }
    let side = words.first { $0 == "left" || $0 == "right" }
    func to(_ way: String) -> Way? { side.flatMap { Way(rawValue: way.isEmpty ? $0 : "\(way) \($0)") } }
    var way: Way? {
        if lower.contains("u-turn") { return .back }
        if lower.hasPrefix("keep left") || lower.hasPrefix("keep right") { return to("keep") }
        let isExit = zip(words, words.dropFirst()).contains { ["take", "use"].contains($0) && $1 == "exit" }
            || lower.contains("take the exit") || lower.contains("use the exit") || has("ramp")
        if isExit { return to("exit") ?? .exit }
        if side != nil { return has("sharp") ? to("sharp") : has("slight") || has("bear") ? to("bear") : to("") }
        return has("continue") || has("straight") || has("proceed") ? .straight : nil
    }
    if has("roundabout") || lower.contains("traffic circle") || has("rotary") {
        let number = (numbers.firstIndex { lower.contains("\($0) exit") } ?? -1) + 1
        return Told(way: number > 0 ? nil : way, roundabout: number, road: road)
    }
    return way == nil && road == nil ? nil : Told(way: way, road: road)
}

/// Notes with the turns among them, in road order, in place of the corners that are the junctions themselves.
public func joinTurns(_ notes: [any Note], _ turns: [Turn]) -> [any Note] {
    let taken = Set(turns.flatMap(\.corners))
    let joined = turns.map { turn in
        var turn = turn
        turn.crest = notes.first { turn.corners.contains($0.id) && !$0.muted }?.crest
        return turn
    }
    return ((joined as [any Note]) + notes.filter { !taken.contains($0.id) }).sorted { $0.entry < $1.entry }
}

/// Parking and arriving are no junctions.
private func isNoTurn(_ text: String) -> Bool {
    let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
    return words.isEmpty || words.contains("arrive") || words.contains("destination")
        || text.lowercased().contains("park your car")
}

private extension Path {
    func wayIn(_ s: Double, _ leg: Double = leg) -> Double {
        PaceNotesCore.heading(place(at: max(0, s - leg)).point, place(at: max(s, 1)).point)
    }

    func wayOn(_ s: Double, _ leg: Double = leg) -> Double {
        PaceNotesCore.heading(place(at: min(s, length - 1)).point, place(at: min(length, s + leg)).point)
    }
}

private func wayFor(_ bend: Double) -> Way {
    let isLeft = bend < 0
    let size = abs(bend)
    if size < straight { return .straight }
    if size < bear { return isLeft ? .bearLeft : .bearRight }
    if size < sharp { return isLeft ? .left : .right }
    return isLeft ? .sharpLeft : .sharpRight
}

private func isAt(_ corner: Corner, _ s: Double) -> Bool {
    corner.entry - beside <= s && corner.exit + beside >= s
}

/// The corners that are the turn itself.
private func junctionCorners(_ corners: [Corner], _ s: Double, _ way: Way) -> [Corner] {
    let isFull = [.left, .right, .sharpLeft, .sharpRight].contains(way)
    return corners.filter { corner in
        guard isAt(corner, s) else { return false }
        return way == .back || (corner.dir == way.side && (isFull || corner.angle <= gentle))
    }
}

/// Into a roundabout, round it, and out again at `s`.
private func ringCorners(_ corners: [Corner], _ s: Double) -> [Corner] {
    var own: [Corner] = []
    var start = s
    for corner in corners.reversed() where corner.entry <= s + beside {
        if corner.exit < start - gap || corner.exit < s - ring { break }
        own.insert(corner, at: 0)
        start = min(start, corner.entry)
    }
    return own
}
