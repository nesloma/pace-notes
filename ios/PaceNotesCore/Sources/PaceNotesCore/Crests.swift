import Foundation

// Crests: places where the road drops out of a driver's sight, from the height of
// the ground along it. Heights are optional: without them there are no crests and
// everything else works as before.
//
// Survey heights are of bare ground, so a bridge shows the valley under it and a
// tunnel the hill on top. Nothing is guessed there: a crest counts only where the
// ground for some way around is as smooth as a road. And as the map can be a few
// metres out, and the hillside beside a road is not flat, it must also be there
// on lines a little to the left and right.

private let step = 10.0 // metres along the path between heights
private let reach = 5 // steps either side that make up a crest: 50 m
private let rise = 0.83 // metres a crest stands above the line joining the road 50 m before and after, on average:
// a little less than a driver's eyes, so two drivers there would not see each other
private let tooHigh = 3.0 // metres, more than a road is built with in 100 m: a hill with a tunnel in it, or a gully beside it
private let level = 0.02 // steepest slope down before a crest, or up after it. A climb that only eases is none.
private let steepest = 0.16 // slope no road keeps up, so that ground is not the road
private let clear = 3 // more steps that must be road beyond those

private let side = 4.0 // metres from the route to the lines either side of it
private let beside = [-75.0, -60, -45, -20, 0, 20, 45, 60, 75] // metres along those lines from a crest
private let riseNear = 0.15 // metres it stands there above the ground 45 m off, or it is only level...
private let riseFar = 0.9 // ...and above the ground 60 and 75 m off, or it is only a bump in the bank

private let hidesFor = 120.0 // metres after a crest in which a corner cannot be seen until the crest

/// Where to ask for heights: every 10 m of the path.
public func heightPoints(_ path: Path) -> [Point] {
    (0...Int(path.length / step)).map { path.place(at: Double($0) * step).point }
}

/// Places that look like crests, from the heights in metres at `heightPoints`, nil where unknown.
public func findCrests(_ path: Path, _ heights: [Double?]) -> [Crest] {
    let road = smooth(roadOnly(heights))
    let rises = road.indices.map { road[$0] - (road.at($0 - reach) + road.at($0 + reach)) / 2 }
    func isCrest(_ i: Int) -> Bool {
        guard rises[i] >= rise && rises[i] <= tooHigh else { return false }
        let before = (road[i] - road[i - reach]) / (Double(reach) * step)
        let after = (road[i + reach] - road[i]) / (Double(reach) * step)
        if before < -level || after > level { return false }
        // Of places on one hill only the most prominent counts, or the first of equals.
        return !(i - reach...i + reach).contains { rises[$0] > rises[i] || (rises[$0] == rises[i] && $0 < i) }
    }
    return rises.indices.filter(isCrest).enumerated().map { n, i in
        let s = Double(i) * step
        let here = path.place(at: s)
        return Crest(id: "crest\(n + 1)", entry: s, at: here.point, heading: here.heading.rounded())
    }
}

/// Where to ask for heights to be sure of those crests: 18 points each, beside the road.
public func pointsBeside(_ path: Path, _ crests: [Crest]) -> [Point] {
    crests.flatMap { crest in
        [-90.0, 90].flatMap { turn in
            beside.map { along in
                let place = path.place(at: crest.entry + along)
                return travel(place.point, place.heading + turn, side)
            }
        }
    }
}

/// The crests that are there on both sides too, from the heights at `pointsBeside`, nil where unknown.
public func confirmCrests(_ crests: [Crest], _ heights: [Double?]) -> [Crest] {
    func isThere(_ n: Int) -> Bool {
        let line = heights.dropFirst(n * beside.count).map { $0 ?? .nan }
        func mean(_ places: Double...) -> Double {
            places.reduce(0) { $0 + line.at(beside.firstIndex(of: $1)!) } / Double(places.count)
        }
        let top = mean(-20, 0, 20)
        let near = top - mean(-45, 45)
        return near >= riseNear && near <= tooHigh && top - mean(-75, -60, 60, 75) >= riseFar
    }
    return crests.enumerated().filter { n, _ in isThere(2 * n) && isThere(2 * n + 1) }.map(\.element)
}

/// Heights with NaN wherever the ground is not, or may not be, the road.
private func roadOnly(_ heights: [Double?]) -> [Double] {
    // The middle of five forgets a stream under the road, or one bad reading.
    let middles = heights.indices.map { i in
        let near = heights[max(0, i - 2)..<min(heights.count, i + 3)].compactMap { $0 }.sorted()
        return near.count < 3 ? .nan : near[near.count / 2]
    }
    let steep = middles.indices.map { !(abs(middles[$0] - middles[max(0, $0 - 1)]) <= steepest * step) }
    return middles.indices.map { i in
        steep[max(0, i - clear)..<min(steep.count, i + clear + 1)].contains(true) ? .nan : middles[i]
    }
}

/// Averages over 50 m, the middle counting most.
private func smooth(_ heights: [Double]) -> [Double] {
    let weights = [1.0, 2, 3, 2, 1]
    return heights.indices.map { i in
        weights.indices.reduce(0) { $0 + weights[$1] * heights.at(i + $1 - 2) } / 9
    }
}

private extension [Double] {
    /// NaN beyond the ends, as wherever a height is unknown.
    func at(_ i: Int) -> Double { indices.contains(i) ? self[i] : .nan }
}

/// Corners and crests as they are called and listed, in road order. Each corner gets
/// `crest`: how far along the path the crest is that is in it, "left 4 over crest",
/// or that hides it, so that it must be told before that crest; or nil. A crest in
/// a corner is part of its note and has no place of its own in the list.
public func joinCrests(_ corners: [Corner], _ crests: [Crest]) -> [any Note] {
    let called = corners.filter { !$0.muted }
    let heard = crests.filter { !$0.muted }
    func isIn(_ crest: Crest, _ corner: Corner) -> Bool {
        crest.entry >= corner.entry && crest.entry <= corner.exit
    }
    func hides(_ crest: Crest, _ corner: Corner) -> Bool {
        crest.entry < corner.entry && corner.entry - crest.entry <= hidesFor
    }
    func crestOf(_ corner: Corner) -> Double? {
        if corner.muted { return nil }
        return (heard.first { isIn($0, corner) } ?? heard.first { hides($0, corner) })?.entry
    }
    let alone = crests.filter { crest in crest.muted || !called.contains { isIn(crest, $0) } }
    let joined = corners.map { corner in
        var corner = corner
        corner.crest = crestOf(corner)
        return corner
    }
    return ((joined as [any Note]) + alone).sorted { $0.entry < $1.entry }
}
