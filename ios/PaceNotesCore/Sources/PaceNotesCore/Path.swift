import Foundation

// Drawn points closer than this are one point: over so short a leg, rounding and
// drawing error turn the heading by anything up to a full reversal.
private let minLeg = 2.0 // metres

// Where separately planned legs are joined, the line can run past the join and
// come back. Two reversals this close together are that, not a road.
private let overshoot = 15.0 // metres
private let reversal = 150.0 // degrees

private let samePlace = 15.0 // metres along the path
private let tie = 1e-6 // metres: this close is the same distance, which each engine rounds its own way

/// A polyline measured by `s`, the distance in metres from its start.
public struct Path: Sendable {
    public struct Place: Sendable {
        public var point: Point
        public var heading: Double
    }

    struct Nearby {
        var s: Double
        /// Metres to the side.
        var lateral: Double
        var heading: Double
        /// Beside the segment, not off one of its ends.
        var inside: Bool
    }

    public let points: [Point]
    /// Metres from the start to each point.
    public let s: [Double]
    /// Compass heading of each segment.
    public let headings: [Double]
    public var length: Double { s[s.count - 1] }

    /// Nil without at least two distinct points.
    public init?(_ rawPoints: [Point]) {
        var points: [Point] = []
        for point in rawPoints where point.longitude.isFinite && point.latitude.isFinite {
            if let last = points.last, distance(last, point) < minLeg { continue }
            points.append(point)
            dropOvershoot(&points)
        }
        if points.count < 2 { return nil }

        var s = [0.0]
        var headings: [Double] = []
        for i in 1..<points.count {
            s.append(s[i - 1] + distance(points[i - 1], points[i]))
            headings.append(PaceNotesCore.heading(points[i - 1], points[i]))
        }
        self.points = points
        self.s = s
        self.headings = headings
    }

    /// Position and heading at a distance along the path.
    public func place(at distance: Double) -> Place {
        let target = clamp(distance, 0, length)
        var low = 0
        var high = points.count - 2
        while low < high {
            let middle = (low + high + 1) / 2
            if s[middle] <= target { low = middle } else { high = middle - 1 }
        }
        let t = (target - s[low]) / (s[low + 1] - s[low])
        let a = points[low]
        let b = points[low + 1]
        return Place(
            point: Point(
                longitude: a.longitude + (b.longitude - a.longitude) * t,
                latitude: a.latitude + (b.latitude - a.latitude) * t),
            heading: headings[low])
    }

    /// The path between two distances, endpoints included.
    public func slice(from: Double, to: Double) -> [Point] {
        let inner = points.indices.filter { s[$0] > from && s[$0] < to }.map { points[$0] }
        return [place(at: from).point] + inner + [place(at: to).point]
    }

    /// Every place on the path that is locally closest to `point` and within
    /// `reach` metres. A road that passes nearby twice yields two places.
    func places(near point: Point, reach: Double) -> [Nearby] {
        var feet: [Nearby] = []
        feet.reserveCapacity(points.count - 1)
        var a = offset(point, points[0])
        for i in 0..<points.count - 1 {
            let b = offset(point, points[i + 1])
            let dx = b.x - a.x
            let dy = b.y - a.y
            let t = clamp(-(a.x * dx + a.y * dy) / (dx * dx + dy * dy), 0, 1)
            feet.append(Nearby(
                s: s[i] + (s[i + 1] - s[i]) * t,
                lateral: hypot(a.x + dx * t, a.y + dy * t),
                heading: headings[i],
                inside: t > 0 && t < 1))
            a = b
        }
        // Of neighbouring segments only the nearest counts, unless the point is beside
        // both, far apart along the road: the two legs of a U-turn or a sharp junction.
        func yields(_ foot: Nearby, to next: Nearby) -> Bool {
            !(foot.inside && abs(next.s - foot.s) > samePlace)
        }
        return feet.indices.filter { i in
            let foot = feet[i]
            if foot.lateral > reach { return false }
            if i > 0, feet[i - 1].lateral < foot.lateral - tie, yields(foot, to: feet[i - 1]) { return false }
            if i < feet.count - 1, feet[i + 1].lateral < foot.lateral - tie, yields(foot, to: feet[i + 1]) { return false }
            return true
        }.map { feet[$0] }
    }
}

/// Cuts out an overshoot that the last point has just completed.
private func dropOvershoot(_ points: inout [Point]) {
    func reverses(_ i: Int) -> Bool {
        abs(turnBetween(heading(points[i - 1], points[i]), heading(points[i], points[i + 1]))) > reversal
    }
    var back = points.count - 2 // where the line turns forwards again
    while back > 1 && reverses(back) {
        var tip = back
        var length = 0.0
        repeat {
            length += distance(points[tip], points[tip - 1])
            tip -= 1
        } while tip > 0 && length <= overshoot && !reverses(tip)
        if tip == 0 || length > overshoot { return }
        points.removeSubrange(tip..<back)
        if distance(points[tip - 1], points[tip]) < minLeg { points.remove(at: tip) }
        back = points.count - 2
    }
}
