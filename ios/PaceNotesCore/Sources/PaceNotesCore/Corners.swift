import Foundation

// Corner detection.
//
// Map geometry is a simplified drawing of the road: straights are often two
// points hundreds of metres apart, bends a handful of points. So point spacing
// says nothing about whether a corner is real, and nothing here discards one
// for being sparsely drawn.
//
//  1. Each vertex turns the road by a known angle. Spread that angle over the
//     stretch of road the vertex stands for. Summed, this is heading along the
//     road, and total turn is conserved.
//  2. Describe the road with as few arcs as stay within a few metres of it.
//     Drawing noise moves the road less than that, so it does not earn an arc.
//  3. Consecutive arcs that bend the same way are one corner. If one arc would
//     do for the whole corner, near enough, it has one grade. Otherwise the
//     grades of its arcs say whether it tightens or opens.

private let jitter = 0.3 // metres of sideways wobble dropped outright
private let drawingError = 2.0 // metres a drawn vertex may stray from the real road
private let spill = 0.35 // how far a turn may reach one way, as a share of the gap the other way
private let step = 2.0 // metres between heading samples
private let smoothing = 14.0 // metres
private let arcError = 3.0 // metres an arc may stray before it is split in two
private let arcDrift = 0.01 // plus this per metre of arc, as heading noise adds up
// The same for a slight swerve that ends heading as it began: a lane shift...
private let swerveError = 5.0
private let sharpSwerveError = 2.0 // ...and for a sharp one: a staggered junction, a small roundabout
private let sameHeading = 10.0 // degrees between its ends that still make it a swerve
private let sharp = 17.0 // degrees off that heading that make it sharp
private let changeError = 2.0 // times that before a corner counts as changing radius
private let changeRatio = 1.7 // and how much the radius must differ to be worth saying
private let bending = 1.0 / 400 // curvature above which the road counts as turning
private let valley = 0.6 // an arc with less than this share of both neighbours' curvature separates them
private let minArc = 10.0 // metres, the shortest arc a radius is measured over
private let minAngle = 14.0 // degrees in a corner
private let minPart = 12.0 // degrees in a part of a corner that gets its own grade
private let longCorner = 90.0 // metres
private let endShift = 3.0 // metres; a turn that moves the route less than this before it ends is noise
private let aboutTurn = 175.0 // degrees at one vertex
private let doubledBack = 1.0 // metres between the legs of a U-turn on the spot

/// Upper radius in metres for grades 1 (tightest) to 6 (gentlest).
let gradeRadii = [20.0, 32, 50, 80, 130, 260]

func gradeForRadius(_ radius: Double) -> Int? {
    gradeRadii.firstIndex { radius <= $0 }.map { $0 + 1 }
}

/// A stretch of steady curvature, between two heading samples.
private struct Arc {
    var from: Int
    var to: Int
    var turn: Double // radians
    var curvature: Double { turn / Double(to - from) / step }
    var degrees: Double { abs(deg(turn)) }
}

/// An arc measured in metres.
private struct Part {
    var from: Double
    var to: Double
    var turn: Double
    var radius: Double { (to - from) / abs(turn) }
    var degrees: Double { abs(deg(turn)) }
}

public func findCorners(_ path: Path) -> [Corner] {
    let curvature = smooth(curvatureAlong(path), width: Int((smoothing / step).rounded()))
    let headings = prefixSums(curvature).map { $0 * step }
    var corners = bends(fitArcs(headings), headings).compactMap { arcs in
        let turn = arcs.reduce(0) { $0 + $1.turn }
        let parts = partsOf(arcs, headings).map { sharpen($0, curvature) }
        return describeBend(path, turn, parts)
    }.filter { !isLooseEnd(path, $0) }
    for i in corners.indices { corners[i].id = "c\(i + 1)" }
    return corners
}

/// A turn so near either end of the route that hardly any road goes the new way.
private func isLooseEnd(_ path: Path, _ corner: Corner) -> Bool {
    let leg = min(corner.apex, path.length - corner.apex)
    return leg * sin(rad(min(corner.angle, 90))) < endShift
}

/// Curvature in radians per metre, right positive, for each step of the road.
private func curvatureAlong(_ path: Path) -> [Double] {
    var cells = [Double](repeating: 0, count: Int((path.length / step).rounded(.up)) + 1)
    let keep = simplify(path)
    for k in keep.indices.dropFirst().dropLast() {
        let (i, j, l) = (keep[k - 1], keep[k], keep[k + 1])
        let before = path.s[j] - path.s[i]
        let after = path.s[l] - path.s[j]
        let turn = rad(turnBetween(chordHeading(path, i, j), chordHeading(path, j, l)))
        if abs(turn) < 1e-6 { continue }
        // Turning round on the spot is not a bend, and could be to either side.
        if abs(turn) > rad(aboutTurn) && min(before, after) * sin(abs(turn)) < doubledBack { continue }

        // A rounded corner strays reach * tan(turn / 4) from its drawn vertex. If
        // the drawing is accurate, that bounds how gradual the turn can be.
        let reach = drawingError / tan(abs(turn) / 4)
        let from = path.s[j] - max(1, min(before / 2, after * spill, reach))
        let to = path.s[j] + max(1, min(after / 2, before * spill, reach))
        let density = turn / (to - from)
        let first = max(0, Int((from / step).rounded(.down)))
        let last = min(cells.count - 1, Int((to / step).rounded(.down)))
        for cell in first...max(first, last) {
            let overlap = min(to, Double(cell + 1) * step) - max(from, Double(cell) * step)
            if overlap > 0 { cells[cell] += density * overlap / step }
        }
    }
    return cells
}

private func chordHeading(_ path: Path, _ i: Int, _ j: Int) -> Double {
    let (x, y) = offset(path.points[i], path.points[j])
    return deg(atan2(x, y))
}

/// Douglas-Peucker. Returns the indices of the points worth keeping.
private func simplify(_ path: Path) -> [Int] {
    let points = path.points
    var keep = [0, points.count - 1]
    var stack = [(0, points.count - 1)]
    while let (from, to) = stack.popLast() {
        let end = offset(points[from], points[to])
        let chord = hypot(end.x, end.y)
        var worst = jitter
        var split = -1
        for i in from + 1..<max(from + 1, to) {
            let p = offset(points[from], points[i])
            let along = chord > 0 ? (p.x * end.x + p.y * end.y) / chord : 0
            let error =
                along <= 0 ? hypot(p.x, p.y)
                : along >= chord ? hypot(p.x - end.x, p.y - end.y)
                : abs(p.x * end.y - p.y * end.x) / chord
            if error > worst {
                worst = error
                split = i
            }
        }
        if split > 0 {
            keep.append(split)
            stack.append((from, split))
            stack.append((split, to))
        }
    }
    return keep.sorted()
}

/// Centred moving average that treats the road beyond either end as straight.
private func smooth(_ values: [Double], width: Int) -> [Double] {
    let half = width / 2
    let sums = prefixSums(values)
    return values.indices.map { i in
        (sums[min(values.count, i + half + 1)] - sums[max(0, i - half)]) / Double(2 * half + 1)
    }
}

private func prefixSums(_ values: [Double]) -> [Double] {
    var sums = [0.0]
    sums.reserveCapacity(values.count + 1)
    for value in values { sums.append(sums[sums.count - 1] + value) }
    return sums
}

/// The road as touching arcs. Splits like Douglas-Peucker, but on heading
/// against distance, where an arc is a straight line.
private func fitArcs(_ headings: [Double]) -> [Arc] {
    var knots = [0]
    var ahead = [headings.count - 1]
    while let to = ahead.last {
        let (error, split) = compareToArc(headings, knots[knots.count - 1], to)
        if error > 1 && split > 0 {
            ahead.append(split)
        } else {
            knots.append(ahead.removeLast())
        }
    }
    // A split can turn out needless once its neighbours are in place.
    var kept = [0]
    for i in knots.indices.dropFirst().dropLast()
    where compareToArc(headings, kept[kept.count - 1], knots[i + 1]).error > 1 {
        kept.append(knots[i])
    }
    kept.append(knots[knots.count - 1])
    return zip(kept, kept.dropFirst()).map { arcBetween(headings, $0, $1) }
}

private func arcBetween(_ headings: [Double], _ from: Int, _ to: Int) -> Arc {
    Arc(from: from, to: to, turn: headings[to] - headings[from])
}

/// How far sideways one arc would move this stretch of road, as a multiple of
/// what is allowed there, and the sample where its heading is most wrong.
private func compareToArc(_ headings: [Double], _ from: Int, _ to: Int) -> (error: Double, split: Int) {
    let perSample = (headings[to] - headings[from]) / Double(to - from)
    var sideways = 0.0
    var furthest = 0.0
    var worst = 0.0
    var split = -1
    for i in from + 1..<max(from + 1, to) {
        let wrong = headings[i] - headings[from] - perSample * Double(i - from)
        sideways += wrong * step
        furthest = max(furthest, abs(sideways))
        if abs(wrong) > worst {
            worst = abs(wrong)
            split = i
        }
    }
    let isSwerve = abs(headings[to] - headings[from]) < rad(sameHeading)
    let base = !isSwerve ? arcError : worst > rad(sharp) ? sharpSwerveError : swerveError
    return (furthest / (base + arcDrift * Double(to - from) * step), split)
}

/// Groups of consecutive arcs that bend the same way.
private func bends(_ arcs: [Arc], _ headings: [Double]) -> [[Arc]] {
    var found: [[Arc]] = []
    var previous = 0.0
    for (i, arc) in arcs.enumerated() {
        let side = abs(arc.curvature) < bending ? 0 : arc.curvature > 0 ? 1.0 : -1.0
        // Two corners stay two if the road clearly straightens between them, even
        // when what is left of the straight still bends a little. But a flat spot in
        // a bend that one arc fits is only the drawing.
        let isValley = i > 0 && i < arcs.count - 1
            && [arcs[i - 1], arcs[i + 1]].allSatisfy {
                $0.degrees >= minAngle && abs(arc.curvature) < valley * side * $0.curvature
            }
            && compareToArc(headings, arcs[i - 1].from, arcs[i + 1].to).error > 1
        if side != 0 && !isValley {
            if side == previous { found[found.count - 1].append(arc) } else { found.append([arc]) }
        }
        previous = isValley ? 0 : side
    }
    return found
}

/// The arcs of a bend that matter: without slight ends, and one if one will do.
private func partsOf(_ arcs: [Arc], _ headings: [Double]) -> [Arc] {
    let first = arcs.firstIndex { $0.degrees >= minPart }
    let last = arcs.lastIndex { $0.degrees >= minPart }
    var parts = arcs
    if let first, let last { parts = Array(arcs[first...last]) }
    let (from, to) = (parts[0].from, parts[parts.count - 1].to)
    let oneWillDo = first == nil || compareToArc(headings, from, to).error <= changeError
    return oneWillDo ? [arcBetween(headings, from, to)] : parts
}

/// The same arc measured in metres, with its ends where the turning really is.
/// Smoothing and sparse vertices smear a turn into the straights beside it, but
/// it keeps its centre, and its spread: an even arc of length L has a variance
/// of L² / 12, and smoothing adds its own.
private func sharpen(_ arc: Arc, _ curvature: [Double]) -> Part {
    var weight = 0.0
    var first = 0.0
    var second = 0.0
    for i in arc.from..<arc.to {
        let share = max(0, arc.turn < 0 ? -curvature[i] : curvature[i])
        let s = (Double(i - arc.from) + 0.5) * step
        weight += share
        first += share * s
        second += share * s * s
    }
    let centre = first / weight
    let variance = second / weight - centre * centre
    let length = sqrt(max(minArc * minArc, 12 * variance - smoothing * smoothing))
    let start = Double(arc.from) * step
    return Part(
        from: start + max(0, centre - length / 2),
        to: start + min(Double(arc.to - arc.from) * step, centre + length / 2),
        turn: arc.turn)
}

/// `turn` is the whole bend's, in radians.
private func describeBend(_ path: Path, _ turn: Double, _ parts: [Part]) -> Corner? {
    let angle = abs(deg(turn))
    // Slight parts inside a corner do not get a say in its grade.
    let graded = parts.filter { $0.degrees >= minPart }
    guard angle >= minAngle, let tightest = graded.min(by: { $0.radius < $1.radius }) else { return nil }
    let radius = tightest.radius
    guard let tightGrade = gradeForRadius(radius) else { return nil }

    let entry = parts[0].from
    let exit = min(path.length, parts[parts.count - 1].to)
    let length = exit - entry
    let apex = (tightest.from + tightest.to) / 2

    // A shape has to be tight all the way round, not just somewhere.
    let average = length / parts.reduce(0) { $0 + abs($1.turn) }
    var shape: Shape?
    if angle >= 140 && angle <= 230 && radius <= 32 && average <= 40 {
        shape = .hairpin
    } else if angle >= 75 && angle <= 105 && radius <= 25 && average <= 32 {
        shape = .square
    }

    var grade = tightGrade
    var change: Change?
    if shape == nil {
        let first = graded[0].radius
        let last = graded[graded.count - 1].radius
        let firstGrade = gradeForRadius(first) ?? 6
        let lastGrade = gradeForRadius(last) ?? 6
        if firstGrade > tightGrade && first > changeRatio * radius {
            grade = firstGrade
            change = Change(kind: .tightens, grade: tightGrade)
        } else if lastGrade > tightGrade && last > changeRatio * radius {
            change = Change(kind: .opens, grade: lastGrade)
        }
    }

    let at = path.place(at: apex)
    return Corner(
        id: "",
        dir: turn > 0 ? .right : .left,
        grade: grade,
        tightGrade: tightGrade,
        shape: shape,
        change: change,
        long: length >= longCorner,
        angle: angle.rounded(),
        radius: radius.rounded(),
        entry: entry.rounded(),
        apex: apex.rounded(),
        exit: exit.rounded(),
        at: at.point,
        heading: at.heading.rounded())
}
