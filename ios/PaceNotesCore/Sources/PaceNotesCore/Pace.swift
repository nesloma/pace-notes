import Foundation

// Predicts how the car will move along the road ahead. It exists only to time
// speech, to carry the car over a gap in GPS and to drive the demo: nothing
// derived from it may be shown or spoken as a speed.

let grid = 5.0 // metres
private let far = 1000.0 // metres; no note is started this early
let speedingUp = 2.0 // m/s²
private let holding = 0.5 // m/s², for a car that has kept one speed for...
private let steadyAfter = 3.0 // ...seconds: at its cruising speed, or behind other traffic
private let slowing = 0.8 // comfortable braking, as a share of comfortable cornering
private let hardest = 5.0 // m/s², how quickly a car faster than predicted can slow
private let creep = 3.0 // m/s, the slowest any corner is taken
private let still = 1.0 // m/s; below this GPS cannot tell whether a car moves

// What is assumed of a driver before any driving has been seen, and the limits
// of what may be learned.
private let assumedCruise = 20.0 // m/s
private let assumedSideways = 3.0 // m/s²
private let sidewaysRange = (low: 1.5, high: 6.0)
private let telling = 50.0 // metres; wider bends than this may not be what holds the car back
private let clear = 150.0 // metres without a corner in which a car goes as fast as it likes

struct Pace {
    /// Seconds from now until things happen; 0 is now, or already.
    struct Ahead {
        var note: any Note
        /// The car is at its entry.
        var entry: Double
        /// It can be seen, which is at the crest that hides it if there is one.
        var seen: Double
        /// The car starts slowing down for it, or is there if it need not.
        var slowing: Double
    }

    /// Muted ones too: they are not called, but they still slow the car.
    let corners: [Corner]
    private var cruise = assumedCruise
    private var sideways = assumedSideways
    private var steady = 0.0 // seconds at one speed, out of corners
    private var last: (s: Double, speed: Double, time: Double)? // the previous sample learned from

    init(_ corners: [Corner]) { self.corners = corners }

    /// Watches how this driver takes bends and straights, about once a second.
    mutating func learn(s: Double, speed: Double, time: Double) {
        let last = last
        if let last, time - last.time < 0.9 { return }
        self.last = (s, speed, time)
        guard let last, s > last.s else { return }

        let near = corners.filter { $0.exit > last.s && $0.entry < s + clear }
        let isSteady = abs(speed - last.speed) < 0.3 && !near.contains { $0.entry < s }
        steady = isSteady ? steady + time - last.time : 0
        if isSteady && near.isEmpty { cruise += (speed - cruise) * 0.1 }
        cruise = max(cruise, speed)
        for corner in near {
            if corner.apex <= last.s || corner.apex > s || corner.radius > telling || speed < creep { continue }
            let felt = clamp(speed * speed / corner.radius, sidewaysRange.low, sidewaysRange.high)
            sideways += (felt - sideways) * 0.25
        }
    }

    /// What the car will do about each of `notes` within reach.
    func ahead(_ notes: [any Note], _ s: Double, _ speed: Double) -> [Ahead] {
        let within = notes.filter { $0.entry - s < far }
        guard let farthest = within.last else { return [] }
        let speeds = speeds(s, speed, to: farthest.entry)
        let seconds = secondsAlong(speeds)
        func secondsTo(_ place: Double) -> Double {
            let at = max(0, place - s) / grid
            let i = Int(at)
            return seconds[i] + (seconds[i + 1] - seconds[i]) * (at - Double(i))
        }
        return within.map { note in
            let entry = secondsTo(note.entry)
            let seen = secondsTo(min(note.entry, note.crest ?? .infinity))
            var i = Int(max(0, note.entry - s) / grid)
            while i > 0 && speeds[i - 1] > speeds[i] + 0.01 { i -= 1 }
            return Ahead(note: note, entry: entry, seen: seen, slowing: min(entry, seconds[i]))
        }
    }

    /// The corner the car is slowing for now, if any.
    func slowingFor(_ s: Double, _ speed: Double) -> Corner? {
        guard let front = corners.first(where: { $0.entry > s }) else { return nil }
        return ahead([front], s, speed).first?.slowing == 0 ? front : nil
    }

    /// Where the car will be `later` seconds from now, and its speed there. One that stands still stays.
    func after(_ later: Double, _ s: Double, _ speed: Double) -> (s: Double, speed: Double) {
        if speed < still { return (s, speed) }
        let speeds = speeds(s, speed, to: s + far)
        let seconds = secondsAlong(speeds)
        var i = 0
        while i < seconds.count - 2 && seconds[i + 1] <= later { i += 1 }
        let share = (later - seconds[i]) / (seconds[i + 1] - seconds[i])
        let then = speeds[i] + (speeds[i + 1] - speeds[i]) * share
        return (s + grid * Double(i) + ((speeds[i] + then) / 2) * (later - seconds[i]), then)
    }

    /// Predicted speed every `grid` metres from `s` to just past `to`, for a car now at `speed`.
    private func speeds(_ s: Double, _ speed: Double, to: Double) -> [Double] {
        var speeds = limits(from: s, to: to)
        speeds[0] = speed
        let gain = steady < steadyAfter ? speedingUp : holding
        for i in 1..<speeds.count {
            let fastest = change(speeds[i - 1], gain)
            speeds[i] = max(min(speeds[i], fastest), change(speeds[i - 1], -hardest))
        }
        return speeds
    }

    /// The most this driver would do every `grid` metres: slow enough for each corner, and for slowing to the next.
    func limits(from: Double, to: Double) -> [Double] {
        var limits = [Double](repeating: cruise, count: Int((to - from) / grid) + 2)
        for corner in corners {
            if corner.exit < from || corner.entry > to + grid { continue }
            let limit = max(creep, sqrt(sideways * corner.radius))
            let first = max(0, Int((corner.entry - from) / grid))
            let last = min(limits.count - 1, Int((corner.exit - from) / grid))
            for i in stride(from: first, through: last, by: 1) { limits[i] = min(limits[i], limit) }
        }
        for i in limits.indices.dropLast().reversed() {
            limits[i] = min(limits[i], change(limits[i + 1], slowing * sideways))
        }
        return limits
    }
}

/// The speed after `grid` metres of speeding up, or of slowing down if `rate` is negative.
private func change(_ speed: Double, _ rate: Double) -> Double {
    sqrt(max(0, speed * speed + 2 * rate * grid))
}

/// Seconds from the first of `speeds` to each.
private func secondsAlong(_ speeds: [Double]) -> [Double] {
    var seconds = [0.0]
    for i in 1..<speeds.count {
        seconds.append(seconds[i - 1] + 2 * grid / max(1, speeds[i - 1] + speeds[i]))
    }
    return seconds
}
