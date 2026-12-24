import Foundation

private let worstAccuracy = 50.0 // metres; vaguer fixes cannot place a car on a bend
private let coast = 6.0 // seconds to go on along the predicted drive after the last good fix
private let forget = 8.0 // seconds off notes after which corners ahead are called afresh
private let atStart = 30.0 // metres from the start that count as waiting there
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
        /// A corner or a turn.
        public var note: any Note
        /// Metres to its entry; 0 while in it.
        public var distance: Double
        /// Metres to a crest before it or in it, if that is still ahead.
        public var crest: Double?
        public var called: Bool
        public var id: String { note.id }
        public var corner: Corner? { note as? Corner }
        public var turn: Turn? { note as? Turn }

        public static func == (a: Upcoming, b: Upcoming) -> Bool {
            a.corner == b.corner && a.turn == b.turn && a.distance == b.distance && a.crest == b.crest
                && a.called == b.called
        }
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
    private let notes: [any Note] // the corners, and any crests and turns between them, in road order
    private var tracker: Tracker
    private var caller: Caller
    private var view = View()
    private var place: (s: Double, speed: Double, time: Double)? // last reliable one
    private var lastFix: Fix?
    private var lastGoodTime: Double?
    private var started: Double?

    /// `seconds` tells how long the voice takes to say a text, if that is known.
    public init(
        _ route: Route, wording: Wording = .numeric, seconds: @escaping (String) -> Double = speechSeconds
    ) {
        self.route = route
        notes = route.notes
        tracker = Tracker(route.path)
        caller = Caller(notes, wording, corners: route.corners, seconds: seconds)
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
            let now = caller.pace.after(max(0, time - place.time), place.s, place.speed)
            // Small corrections must not make the countdown run backwards.
            let wobble = view.s - now.s
            view.s = min(route.path.length, wobble > 0 && wobble < 15 ? view.s : now.s)
            let here = route.path.place(at: view.s)
            view.point = here.point
            view.heading = here.heading

            if view.s >= route.path.length - finish {
                view.status = .finished
            } else {
                view.say = caller.step(s: view.s, speed: now.speed, time: time, busy: busy)
                view.next = ahead()
            }
        } else if fix != nil, isWaitingAtStart {
            view.say = caller.open(time: time, busy: busy)
        }
        if view.say != nil { view.stats.called = caller.called }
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
                caller.rewind(result.s, fix.time)
                view.s = result.s
            }
            place = (result.s, view.speed, fix.time)
            caller.pace.learn(s: result.s, speed: view.speed, time: fix.time)
        }
        view.status = result.status
    }

    private var isWaitingAtStart: Bool {
        guard view.status == .locating, place == nil, let point = view.point else { return false }
        return distance(point, route.path.points[0]) < atStart
    }

    /// The next corners and turns, each with the distance to a crest before or in it, if that is still ahead.
    private func ahead() -> [Upcoming] {
        var next: [Upcoming] = []
        var crest: Double?
        for note in notes where note.exit > view.s && !note.muted {
            if note.kind == .crest {
                crest = crest ?? note.entry - view.s
                continue
            }
            if hasCrest(note), let top = note.crest, top > view.s { crest = crest ?? top - view.s }
            next.append(Upcoming(
                note: note, distance: max(0, note.entry - view.s), crest: crest,
                called: caller.status(note.id) == .called))
            crest = nil
            if next.count == shown { break }
        }
        return next
    }
}
