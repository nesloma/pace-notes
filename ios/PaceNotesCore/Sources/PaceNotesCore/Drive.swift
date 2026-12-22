import Foundation

private let worstAccuracy = 50.0 // metres; vaguer fixes cannot place a car on a bend
private let coast = 3.0 // seconds to dead-reckon after the last good fix
private let forget = 8.0 // seconds off notes after which corners ahead are called afresh
private let finish = 25.0 // metres from the end that count as arriving
private let shown = 4

/// One run of a route: fixes and clock ticks in, what to show and say out.
public final class Drive {
    public enum Status: String, Sendable {
        case waiting, locating, on, off, finished
        case weakGPS = "weak-gps"
        case wrongWay = "wrong-way"
    }

    public struct Upcoming: Identifiable, Equatable, Sendable {
        public var corner: Corner
        /// Metres to its entry; 0 while in it.
        public var distance: Double
        public var called: Bool
        public var id: String { corner.id }
    }

    public struct Stats: Equatable, Sendable {
        public var distance = 0.0
        public var time = 0.0
        public var topSpeed = 0.0
        public var called = 0
        public init() {}
    }

    public struct View: Equatable, Sendable {
        public var status = Status.waiting
        public var s = 0.0
        public var speed = 0.0
        public var point: Point?
        public var heading: Double?
        /// Nearest first. Empty unless the car's place on the route is known.
        public var next: [Upcoming] = []
        public var say: Call?
        public var stats = Stats()
        public init() {}
    }

    private let route: Route
    private var tracker: Tracker
    private var caller: Caller
    private var view = View()
    private var place: (s: Double, time: Double)? // last reliable one
    private var lastFix: Fix?
    private var lastGoodTime: Double?
    private var started: Double?

    public init(_ route: Route, wording: Wording = .numeric) {
        self.route = route
        tracker = Tracker(route.path)
        caller = Caller(route.corners, wording)
    }

    /// Call about ten times a second, with `fix` only when a new one has arrived.
    public func step(time: Double, fix: Fix? = nil, busy: Bool = false) -> View {
        view.say = nil
        view.next = []
        if view.status == .finished { return view }

        started = started ?? time
        view.stats.time = time - started!
        if let fix { take(fix) }
        if let lastGoodTime, time - lastGoodTime > coast { view.status = .weakGPS }

        if view.status == .on, let place {
            let elapsed = min(coast, max(0, time - place.time))
            let reached = place.s + view.speed * elapsed
            // Small corrections must not make the countdown run backwards.
            let wobble = view.s - reached
            view.s = min(route.path.length, wobble > 0 && wobble < 15 ? view.s : reached)
            let here = route.path.place(at: view.s)
            view.point = here.point
            view.heading = here.heading

            if view.s >= route.path.length - finish {
                view.status = .finished
            } else {
                view.say = caller.step(s: view.s, speed: view.speed, time: time, busy: busy)
                view.stats.called += view.say?.corners.count ?? 0
                view.next = ahead()
            }
        }
        return view
    }

    private func take(_ fix: Fix) {
        guard fix.accuracy <= worstAccuracy else {
            if lastGoodTime == nil { view.status = .weakGPS }
            return
        }
        if let lastFix, fix.time <= lastFix.time { return }

        let moved = lastFix.map { distance($0.point, fix.point) } ?? 0
        let elapsed = lastFix.map { fix.time - $0.time } ?? 0
        let result = tracker.step(fix)
        view.speed = fix.speed ?? tracker.speed
        view.stats.topSpeed = max(view.stats.topSpeed, view.speed)
        // While parked, GPS wander is not distance travelled.
        if view.speed > 1 && moved < max(50, elapsed * 90) { view.stats.distance += moved }

        lastFix = fix
        lastGoodTime = fix.time
        view.point = fix.point
        view.heading = fix.heading ?? view.heading

        if result.status == .on {
            if let place, view.status != .on, fix.time - place.time > forget {
                caller.rewind(result.s)
                view.s = result.s
            }
            place = (result.s, fix.time)
        }
        view.status = result.status
    }

    private func ahead() -> [Upcoming] {
        route.corners.lazy
            .filter { $0.exit > self.view.s && !$0.muted }
            .prefix(shown)
            .map { Upcoming(corner: $0, distance: max(0, $0.entry - self.view.s), called: self.caller.status($0.id) == .called) }
    }
}
