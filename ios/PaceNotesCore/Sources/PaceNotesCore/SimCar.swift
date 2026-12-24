import Foundation

private let tick = 0.1 // seconds

/// A car that drives a route by itself, as `Pace` expects of a driver it has not yet seen, and
/// reports GPS fixes. Used by the demo and tests.
public struct SimCar {
    private let path: Path
    private let limits: [Double]
    private var time = 0.0
    private var s = 0.0
    private var speed = 0.0

    public init(_ route: Route) {
        path = route.path
        limits = Pace(route.corners).limits(from: 0, to: route.path.length)
    }

    /// Moves on by `dt` seconds. Nil once it has arrived.
    public mutating func step(_ dt: Double) -> Fix? {
        guard s < path.length else { return nil }
        time += dt
        var left = dt
        while left > 1e-9 && s < path.length {
            let tick = min(tick, left)
            speed = min(speed + speedingUp * tick, limit(at: s))
            s = min(path.length, s + speed * tick)
            left -= tick
        }
        if s >= path.length { speed = 0 }
        let here = path.place(at: s)
        return Fix(point: here.point, accuracy: 5, speed: speed, heading: here.heading, time: time)
    }

    private func limit(at s: Double) -> Double {
        let i = min(Int(s / grid), limits.count - 2)
        return limits[i] + (limits[i + 1] - limits[i]) * clamp(s / grid - Double(i), 0, 1)
    }
}
