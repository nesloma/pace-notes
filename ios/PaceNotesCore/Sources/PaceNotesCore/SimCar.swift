import Foundation

private let cruise = 20.0 // m/s
private let cornering = 3.0 // m/s², comfortable sideways
private let accelerating = 2.0 // m/s²
private let braking = 2.5 // m/s²
private let creep = 3.0 // m/s, the slowest any corner is taken
private let grid = 5.0 // metres

/// A car that drives a route by itself and reports GPS fixes. Used by the demo and tests.
public struct SimCar {
    private let path: Path
    private let limits: [Double]
    private var time = 0.0
    private var s = 0.0
    private var speed = 0.0

    public init(_ route: Route) {
        path = route.path
        limits = speedLimits(route)
    }

    /// Moves on by `dt` seconds, best kept to about 0.1. Nil once it has arrived.
    public mutating func step(_ dt: Double) -> Fix? {
        guard s < path.length else { return nil }
        time += dt
        speed = min(speed + accelerating * dt, limit(at: s))
        s = min(path.length, s + speed * dt)
        let here = path.place(at: s)
        return Fix(point: here.point, accuracy: 5, speed: speed, heading: here.heading, time: time)
    }

    private func limit(at s: Double) -> Double {
        let i = min(Int(s / grid), limits.count - 2)
        return limits[i] + (limits[i + 1] - limits[i]) * clamp(s / grid - Double(i), 0, 1)
    }
}

/// Speed allowed every `grid` metres: slow enough for each corner and for braking to the next.
private func speedLimits(_ route: Route) -> [Double] {
    var limits = [Double](repeating: cruise, count: Int((route.path.length / grid).rounded(.up)) + 1)
    for corner in route.corners {
        let speed = max(creep, sqrt(cornering * corner.radius))
        let first = max(0, Int(corner.entry / grid))
        let last = min(limits.count - 1, Int((corner.exit / grid).rounded(.up)))
        for i in first...max(first, last) { limits[i] = min(limits[i], speed) }
    }
    for i in limits.indices.dropLast().reversed() {
        limits[i] = min(limits[i], sqrt(limits[i + 1] * limits[i + 1] + 2 * braking * grid))
    }
    return limits
}
