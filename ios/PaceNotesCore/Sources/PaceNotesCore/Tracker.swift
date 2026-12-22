import Foundation

// Where on the route is the car?
//
// Several guesses are kept at once, each a distance along the path, a direction
// of travel (+1 along the route, -1 against it) and a running cost. Every fix
// extends each guess to the places near the fix, or lets it coast at a price.
// Costs are squared standard deviations; the cheapest guess always costs 0.

private let fitLimit = 10.0 // a place that explains a fix worse than this is not a match
private let miss = 8.0 // cost of ignoring a fix and coasting
private let jump = 22.0 // cost of appearing somewhere unrelated
// More than two missed fixes, as when the route itself turns round.
private let flip = 20.0 // cost of turning round
private let against = 3.0 // cost of starting out against the route...
private let againstPerFix = 0.3 // ...and of carrying on that way
private let notAtStart = 3.0 // cost of first appearing far along the route
private let hopeless = 30.0 // guesses this much worse than the best are dropped
private let maxGuesses = 8

private let rivalGap = 30.0 // metres: closer guesses describe the same place
private let sure = 6.0 // lead over every rival needed to claim a position
private let sureEnough = 2.5 // lead needed to keep it, or to claim it after a long wait
private let longWait = 300.0 // metres driven without a claim
private let lostAfter = 3 // unmatched fixes in a row
private let uselessAccuracy = 100.0 // metres
private let moving = 2.5 // m/s; below this a heading means nothing
private let baseline = 6.0 // seconds of fixes used to work out missing speed or heading

struct Tracker {
    struct Result {
        var status = Drive.Status.locating
        var s = 0.0
    }

    private struct Guess {
        var s: Double
        var dir: Double
        var cost: Double
        var variance: Double
        var run: Double // metres driven since it appeared
        var misses = 0
        var before = 0.0 // `s` at the previous fix
    }

    private struct Motion {
        var speed: Double
        var compass: Double?
        var chord = 0.0 // metres over which a derived heading was measured
        var blur = 0.0 // degrees of doubt in it
        var derived: Bool // speed was worked out, not reported
    }

    private let path: Path
    private let closed: Bool
    private var guesses: [Guess] = [] // best first
    private var recent: [Fix] = [] // believable fixes from the last few seconds
    private var time: Double?
    private(set) var speed = 0.0
    private var unmatched = 0
    private var waited = 0.0 // metres since a position was last claimed
    private var located = false // has ever been on the route
    private var result = Result()

    init(_ path: Path) {
        self.path = path
        closed = path.length > 200 && distance(path.points[0], path.points[path.points.count - 1]) < 40
    }

    mutating func step(_ fix: Fix) -> Result {
        let dt = time.map { fix.time - $0 } ?? 0
        if time != nil && dt <= 0 { return result }
        if !(fix.accuracy <= uselessAccuracy) { return result }

        let sigma = hypot(6, fix.accuracy * 0.7)
        let motion = measureMotion(fix, sigma, dt)
        let travelled = (speed + motion.speed) / 2 * dt
        let drift = (0.5 + 0.1 * motion.speed + 0.5 * dt + (motion.derived ? 2 : 0)) * dt
        time = fix.time
        speed = motion.speed

        let coasted = guesses.map { guess in
            var guess = guess
            guess.s = wrap(guess.s + guess.dir * travelled)
            guess.variance += drift * drift
            return guess
        }
        let matched = match(fix, sigma, motion, coasted, travelled)
        unmatched = matched.isEmpty ? unmatched + 1 : 0
        let missed = coasted.map { guess in
            var guess = guess
            guess.cost += miss
            guess.misses += 1
            return guess
        }
        guesses = unmatched >= lostAfter ? [] : prune(matched + missed)

        result = judge(sigma, travelled)
        if guesses.first?.misses ?? 0 == 0 { recent.append(fix) }
        return result
    }

    /// Speed and heading from the device, or from the last few fixes if it gives none.
    private mutating func measureMotion(_ fix: Fix, _ sigma: Double, _ dt: Double) -> Motion {
        while recent.count > 1 && fix.time - recent[0].time > baseline { recent.removeFirst() }
        var motion = Motion(speed: fix.speed ?? 0, compass: fix.heading, derived: fix.speed == nil)

        if let since = recent.first, fix.speed == nil || fix.heading == nil {
            let gap = distance(since.point, fix.point)
            let noise = sigma * 1.4
            if fix.speed == nil {
                // Noise alone makes a parked car seem to move, so take its share out.
                motion.speed = sqrt(max(0, gap * gap - noise * noise)) / (fix.time - since.time)
                if recent.count > 1 { motion.speed = clamp(motion.speed, speed - 8 * dt, speed + 8 * dt) }
            }
            if fix.heading == nil && gap > noise * 1.5 {
                motion.compass = heading(since.point, fix.point)
                motion.chord = gap
                motion.blur = 57 * noise / gap
            }
        }
        if motion.speed < moving { motion.compass = nil }
        return motion
    }

    /// Every place and direction that explains this fix, reached the cheapest way.
    private func match(
        _ fix: Fix, _ sigma: Double, _ motion: Motion, _ coasted: [Guess], _ travelled: Double
    ) -> [Guess] {
        // GPS error drifts slowly, so fixes in quick succession are largely the
        // same evidence repeated, above all in a parked car.
        let weight = clamp(travelled / 25, 0.05, 0.4)
        var matched: [Guess] = []
        for place in path.places(near: fix.point, reach: sigma * sqrt(fitLimit)) {
            for dir in [1.0, -1.0] {
                let off = place.lateral / sigma
                let fit = off * off + headingCost(place, dir, motion)
                if fit > fitLimit { continue }
                var guess = cheapestOrigin(place.s, dir, coasted, sigma)
                guess.cost += fit * weight + (dir < 0 ? againstPerFix : 0)
                matched.append(guess)
            }
        }
        return matched
    }

    private func headingCost(_ place: Path.Nearby, _ dir: Double, _ motion: Motion) -> Double {
        guard let compass = motion.compass else { return 0 }
        var expected = place.heading
        if motion.chord > 0 {
            // A derived heading looks back over the last stretch, so compare like with like.
            let back = path.place(at: place.s - dir * motion.chord).point
            let here = path.place(at: place.s).point
            if distance(back, here) > motion.chord / 4 {
                expected = heading(back, here) + (dir < 0 ? 180 : 0)
            }
        }
        let error = abs(turnBetween(dir > 0 ? expected : expected + 180, compass))
        let cost = max(0, error - 10) / (25 + motion.blur)
        return cost * cost
    }

    private func cheapestOrigin(_ s: Double, _ dir: Double, _ coasted: [Guess], _ sigma: Double) -> Guess {
        let noise = sigma * sigma
        let penalty = dir < 0 ? against : 0
        var best = Guess(s: s, dir: dir, cost: jump + penalty, variance: noise, run: 0)
        if coasted.isEmpty {
            let expected = result.s // the start, or where the route was left
            best.cost = notAtStart * min(1, abs(s - expected) / 1000) + penalty
            return best
        }
        for guess in coasted {
            let surprise = gap(guess.s, s)
            let cost = guess.cost + surprise * surprise / (guess.variance + noise)
            if guess.dir == dir {
                if cost >= best.cost { continue }
                // Blend prediction and measurement by how much each is trusted.
                let gain = guess.variance / (guess.variance + noise)
                best = Guess(
                    s: wrap(guess.s + gain * surprise), dir: dir, cost: cost,
                    variance: guess.variance * (1 - gain),
                    run: guess.run + dir * gap(guess.before, guess.s + gain * surprise))
            } else if cost + flip < best.cost {
                best = Guess(s: s, dir: dir, cost: cost + flip, variance: noise, run: 0)
            }
        }
        return best
    }

    private mutating func judge(_ sigma: Double, _ travelled: Double) -> Result {
        guard let best = guesses.first else {
            return Result(status: unmatched >= lostAfter ? .off : .locating, s: result.s)
        }
        for i in guesses.indices { guesses[i].before = guesses[i].s }

        let rival = guesses.first { $0.dir != best.dir || abs($0.s - best.s) > rivalGap }
        let lead = rival?.cost ?? .infinity
        let wanted: Drive.Status = best.dir > 0 ? .on : .wrongWay
        let step = abs(gap(result.s, best.s))
        let holding = result.status == wanted && step < travelled + rivalGap
        let needed = holding || waited > longWait ? sureEnough : sure
        let moved = best.run > (best.dir > 0 ? 10 : 20) + sigma
        // On a loop, a car waiting just behind the start is not about to finish.
        let tail = path.length - min(200, path.length / 4)
        let tooSoon = closed && !located && best.dir > 0 && best.s > tail

        let sureOfIt = lead >= needed && (moved || holding) && !tooSoon && best.misses < lostAfter
        let status = sureOfIt ? wanted : .locating
        if status == .on { located = true }
        waited = status == .locating ? waited + travelled : 0

        // Small corrections never move the car backwards.
        let back = result.s - best.s
        let hold = status == .on && holding && back > 0 && back < rivalGap
        return Result(status: status, s: hold ? result.s : best.s)
    }

    // Until the car is first located, a loop has no ends: s runs from its finish to its start.
    private func wrap(_ s: Double) -> Double {
        if !closed || located { return clamp(s, 0, path.length) }
        return s < 0 ? s + path.length : s > path.length ? s - path.length : s
    }

    private func gap(_ from: Double, _ to: Double) -> Double {
        let plain = to - from
        if !closed || located || abs(plain) <= path.length / 2 { return plain }
        return plain > 0 ? plain - path.length : plain + path.length
    }

    private func prune(_ guesses: [Guess]) -> [Guess] {
        let sorted = guesses.enumerated()
            .sorted { ($0.element.cost, $0.offset) < ($1.element.cost, $1.offset) }
            .map(\.element)
        guard let lowest = sorted.first?.cost else { return [] }
        var kept: [Guess] = []
        for guess in sorted {
            if kept.count == maxGuesses || guess.cost > lowest + hopeless { break }
            if kept.contains(where: { $0.dir == guess.dir && abs($0.s - guess.s) < rivalGap / 2 }) { continue }
            kept.append(guess)
        }
        return kept.map { guess in
            var guess = guess
            guess.cost -= lowest
            return guess
        }
    }
}
