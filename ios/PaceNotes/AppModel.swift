import MapKit
import Observation
import PaceNotesCore
import UIKit

/// The app's state, and everything a person can do to it.
@MainActor @Observable
final class AppModel {
    /// One for the phone's screen and the car's.
    static let shared = AppModel()

    enum Screen: Hashable { case route, notes, settings }

    enum Planning: Equatable {
        case destination(String), loop
        case failed(PlanIssue)
    }

    /// How far the search for the chosen route's crests has come.
    enum CrestSearch {
        case off, looking, found
        /// No connection. It goes on by itself once there is one.
        case waiting
        /// Outside the survey, or it did not answer.
        case unknown
    }

    struct Summary {
        /// As it was planned.
        var route: Route
        /// Corners there were to call, also on roads taken to get back to the route.
        var corners: Int
        var finished: Bool
        var stats: Drive.Stats
        var recording: Recording?
    }

    // Parked
    var path: [Screen] = []
    var planning: Planning?
    private(set) var plan: Plan?
    private(set) var crestSearch = CrestSearch.off

    // Driving
    private(set) var driving: Route?
    private(set) var view = Drive.View()
    /// Whether the car has been on the route yet.
    private(set) var hasSetOff = false
    private(set) var isRerouting = false
    /// Why the last search for another way found none.
    private(set) var rerouteIssue: PlanIssue?
    private(set) var accuracy = 0.0
    private(set) var summary: Summary?

    var preferences: Preferences {
        didSet {
            store.preferences = preferences
            voice.isEnabled = preferences.sound
            if preferences.findsCrests != oldValue.findsCrests { lookForCrests() }
        }
    }

    private let store = Store()
    private let location = LocationService()
    private let voice = Voice()
    private let planner = Planner()
    private let live = LiveDisplay()
    private var reviews: [Review]
    private var task: Task<Void, Never>?
    private var crestTask: Task<Void, Never>?
    private var again: (() -> Void)?
    private var drive: Drive?
    private var ticker: Timer?
    private var newFix: Fix?
    private var recording: Recording?
    /// Another way is looked for once the car has been off its route for a while.
    private static let patience = (off: 6.0, wrongWay: 12.0, again: 20.0) // seconds
    private var strayed: Double? // since when
    private var lastReroute = -Double.infinity
    private var rerouteTask: Task<Void, Never>?
    /// The route as the map gives it, and what was driven and called of those before it.
    private var planned: Route?
    /// Metres along it at which the road that was first planned goes on: more than 0 on a way back to it.
    private var joins = 0.0
    private var before = (stats: Drive.Stats(), corners: 0)

    private init() {
        preferences = store.preferences
        reviews = store.reviews
        voice.isEnabled = preferences.sound
    }

    // MARK: Planning

    var isAskingForLocation: Bool { planning != nil && location.isUndecided }

    func go(to text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        planRoute(to: text) { [planner] in try await planner.roads.find(text, near: $0) }
    }

    func go(to suggestion: MKLocalSearchCompletion) {
        planRoute(to: suggestion.title) { [planner] _ in try await planner.roads.find(suggestion) }
    }

    func findLoop() {
        makePlan(.loop) { [planner, size = preferences.loop] start in
            try await planner.loop(size, from: start)
        }
    }

    func tryAgain() { again?() }

    func cancelPlanning() {
        task?.cancel()
        planning = nil
    }

    /// Leaves the chosen route for the first screen.
    func closePlan() { path = [] }

    func select(_ option: Plan.Option) {
        plan?.selected = option.id
        lookForCrests()
    }

    private func planRoute(to name: String, find: @escaping (Point) async throws -> Place) {
        makePlan(.destination(name)) { [planner, winding = preferences.prefersWinding] start in
            try await planner.destination(try await find(start), from: start, preferWinding: winding)
        }
    }

    private func makePlan(_ kind: Planning, _ make: @escaping (Point) async throws -> Plan) {
        task?.cancel()
        if summary != nil { closeSummary() } // the car's screen does not wait for the phone's
        again = { [weak self] in self?.makePlan(kind, make) }
        planning = kind
        task = Task {
            do {
                let made = try await make(Point(try await location.currentPlace()))
                try Task.checkCancellation()
                plan = made
                planning = nil
                path = [.route]
                lookForCrests()
            } catch {
                if !Task.isCancelled { planning = .failed(error as? PlanIssue ?? .failed) }
            }
        }
    }

    // MARK: Notes

    /// The planned route's corners, crests and turns in the order of the road, with corrections.
    var notes: [any Note] { plan.map { corrected($0.route).notes } ?? [] }

    /// The route being looked at before starting, with corrections.
    var chosen: Route? { path.first == .route ? plan.map { corrected($0.route) } : nil }

    /// Its corners alone. Each knows the crest that is in it.
    var corners: [Corner] { plan.map { corrected($0.route).corners } ?? [] }

    func corrected(_ route: Route) -> Route {
        var route = route
        route.crests = preferences.findsCrests ? reviewCrests(route.crests, reviews) : []
        route.corners = joinCrests(applyReviews(route.corners, reviews), route.crests).compactMap { $0 as? Corner }
        return route
    }

    /// Makes the corner's note what `edited` says. Values the same as the map's are not stored.
    func save(_ edited: Corner) {
        guard let original = generated(edited.id) else { return }
        var shape: Changes.ShapeChange?
        if edited.shape != original.shape { shape = edited.shape.map { .to($0) } ?? Changes.ShapeChange.none }
        let changes = Changes(
            dir: edited.dir == original.dir ? nil : edited.dir,
            grade: edited.grade == original.grade ? nil : edited.grade,
            shape: shape,
            remark: edited.remark,
            muted: edited.muted ? true : nil)
        reviews = changes.isEmpty ? removeReview(reviews, original) : putReview(reviews, Review(original, changes))
        store.reviews = reviews
    }

    func resetNote(_ id: String) {
        guard let original = generated(id) else { return }
        reviews = removeReview(reviews, original)
        store.reviews = reviews
    }

    private func generated(_ id: String) -> Corner? { plan?.route.corners.first { $0.id == id } }

    /// Turns a crest off, or on again.
    func setCalled(_ crest: Crest, _ isCalled: Bool) {
        reviews = isCalled ? removeReview(reviews, crest) : putReview(reviews, Review(crest, Changes(muted: true)))
        store.reviews = reviews
    }

    /// Asks for the heights along the chosen route, and finds its crests in them. Nothing ever waits for this.
    private func lookForCrests() {
        crestTask?.cancel()
        crestSearch = .off
        guard preferences.findsCrests, let option = plan?.option else { return }
        if !option.heights.isEmpty { return crestSearch = .found }
        crestSearch = .looking
        let survey = Heights(onWaiting: { [weak self] isWaiting in
            Task { @MainActor in
                if self?.crestSearch == (isWaiting ? .looking : .waiting) { self?.crestSearch = isWaiting ? .waiting : .looking }
            }
        })
        crestTask = Task {
            do {
                // Somebody comparing routes has not chosen one yet, and only a chosen one is sent.
                try await Task.sleep(for: .seconds(2))
                guard path.first == .route else { return crestSearch = .off } // turned back
                let (heights, crests) = try await survey.survey(option.route.path)
                try Task.checkCancellation()
                guard heights.contains(where: { $0 != nil }) else { return crestSearch = .unknown }
                plan?.options[option.id].heights = heights
                plan?.options[option.id].route.crests = crests
                crestSearch = .found
            } catch {
                if !Task.isCancelled { crestSearch = .unknown }
            }
        }
    }

    // MARK: The voice

    /// Says the notes, even when they are off while driving: someone asked to hear them.
    func hear(_ notes: [any Note]) { voice.hear(phraseFor(notes, preferences.wording)) }

    // MARK: Driving

    func startDrive() {
        guard let plan else { return }
        begin(plan.route)
        task = Task {
            do {
                try await location.start(
                    onFix: { [weak self] in self?.newFix = $0 },
                    onDenied: { [weak self] in self?.abandonDrive(.locationOff) })
                // Stopped while permission was being asked for.
                if driving == nil { location.stop() }
            } catch {
                abandonDrive(error as? PlanIssue ?? .failed)
            }
        }
    }

    func startDemo() {
        guard let path = Path(demoPoints()) else { return }
        startDemo(on: Route(name: "Demo stage", kind: .demo, path: path, corners: findCorners(path)))
    }

    private func startDemo(on route: Route) {
        begin(route)
        var car = SimCar(driving ?? route)
        let started = now()
        var driven = 0.0
        var nextFix = 0.0
        startTicker { [weak self] in
            // Keep to the clock even when ticks come late, or its fixes would look old.
            var fix: Fix?
            while started + driven < now() {
                fix = car.step(0.1)
                driven += 0.1
            }
            guard driven >= nextFix, var fix else { return }
            nextFix = driven + 1
            fix.time += started
            self?.newFix = fix
        }
    }

    func stopDrive() {
        guard let driving else { return }
        let worthSaving = driving.kind != .demo && (recording?.fixes.count ?? 0) > 1
        var stats = view.stats
        stats.distance += before.stats.distance
        stats.time += before.stats.time
        stats.topSpeed = max(stats.topSpeed, before.stats.topSpeed)
        stats.called += before.stats.called
        summary = Summary(
            route: plan.map { corrected($0.route) }.flatMap { $0.kind == driving.kind ? $0 : nil } ?? driving,
            corners: before.corners + driving.calledCorners.count, finished: view.status == .finished, stats: stats,
            recording: worthSaving ? recording : nil)
        endDrive()
    }

    func closeSummary() {
        summary = nil
        plan = nil
        path = []
    }

    private func abandonDrive(_ issue: PlanIssue) {
        endDrive()
        path = []
        again = nil
        planning = .failed(issue)
    }

    private func begin(_ route: Route) {
        cancelPlanning()
        summary = nil
        view = Drive.View()
        hasSetOff = false
        before = (Drive.Stats(), 0)
        lastReroute = -.infinity
        joins = 0
        let called = follow(route)
        recording = Recording(called, preferences.wording)
        voice.start()
        live.start(liveState(called), at: now())
        UIApplication.shared.isIdleTimerDisabled = true
        startTicker {}
    }

    /// Calls the notes of `route` from now on. Returns it with corrections.
    @discardableResult
    private func follow(_ route: Route) -> Route {
        planned = route
        let corrected = corrected(route)
        drive = Drive(corrected, wording: preferences.wording, seconds: voice.seconds)
        driving = corrected
        strayed = nil
        return corrected
    }

    private func endDrive() {
        ticker?.invalidate()
        ticker = nil
        stopRerouting()
        planned = nil
        location.stop()
        voice.stop()
        live.end()
        drive = nil
        recording = nil
        newFix = nil
        driving = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Ten times a second: any new fix goes in, and what to show and say comes out.
    private func startTicker(before: @escaping @MainActor () -> Void) {
        ticker?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                before()
                self?.tick()
            }
        }
        // Common modes, so that touching the map does not hold up the notes.
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        guard let drive else { return }
        let time = now()
        let fix = newFix
        newFix = nil
        if let fix {
            recording?.add(fix)
            accuracy = fix.accuracy
        }
        view = drive.step(time: time, fix: fix, busy: voice.isBusy)
        if let say = view.say {
            voice.say(say.text)
            recording?.said(say.text, time: time, s: view.s)
        }
        if view.s > 0 { hasSetOff = true }
        if view.status == .finished && !voice.isBusy { return stopDrive() }
        watch(time)
        if let driving { live.show(liveState(driving), at: time) }
    }

    private func liveState(_ route: Route) -> LiveDrive.ContentState {
        .init(view, on: route, pause)
    }

    /// Why nothing is being called.
    var pause: Pause? {
        Pause(view.status, hasSetOff: hasSetOff, isRerouting: isRerouting, rerouteIssue)
    }

    // MARK: Off the route

    /// Looks for a way back when the car has left the route and stays off it.
    private func watch(_ time: Double) {
        guard hasSetOff || view.stats.distance > 200, driving?.kind != .demo else { return }
        let patience: Double
        switch view.status {
        case .off: patience = Self.patience.off
        case .wrongWay: patience = Self.patience.wrongWay
        case .on, .finished:
            strayed = nil
            return stopRerouting()
        case .waiting, .locating, .weakGPS: return // not known to be anywhere
        }
        strayed = strayed ?? time
        guard !isRerouting, time - strayed! >= patience, time - lastReroute >= Self.patience.again else { return }
        // Someone who also leaves the way back does not want to go back.
        findWayOn(isDone: view.s < joins)
    }

    /// The driver wants another way, and not back.
    func reroute() { findWayOn(isDone: true) }

    private func findWayOn(isDone: Bool) {
        guard let here = view.point, let route = planned, route.kind != .demo, !isRerouting else { return }
        lastReroute = now()
        isRerouting = true
        rerouteIssue = nil
        let stray = Planner.Stray(
            s: view.s, here: here, heading: view.heading, isDone: isDone,
            // Whoever turned down the quickest road once would do so again.
            preferWinding: preferences.prefersWinding || plan?.selected != 0)
        rerouteTask = Task { [planner] in
            do {
                let way = try await planner.wayOn(route, stray)
                if Task.isCancelled { return }
                isRerouting = false
                change(to: way.route)
                joins = way.joins
            } catch {
                if Task.isCancelled { return }
                // The old route stays, and it tries again in a while.
                isRerouting = false
                rerouteIssue = error as? PlanIssue ?? .failed
            }
        }
    }

    private func stopRerouting() {
        rerouteTask?.cancel()
        rerouteTask = nil
        isRerouting = false
        rerouteIssue = nil
    }

    private func change(to route: Route) {
        rerouteIssue = nil
        let driven = driving?.calledCorners.filter { $0.exit <= view.s }.count ?? 0
        before.corners += driven
        before.stats.distance += view.stats.distance
        before.stats.time += view.stats.time
        before.stats.topSpeed = max(before.stats.topSpeed, view.stats.topSpeed)
        before.stats.called += view.stats.called
        view = Drive.View()
        recording?.changed(to: follow(route), time: now())
        voice.say("new route")
    }

    #if DEBUG
    private(set) var showsEditor = false
    private(set) var showsWords = false
    private(set) var previewsCar = false
    private(set) var previewsLive = false

    /// Opens a screen with the demo road, for screenshots: `-show route`, or `route-offline` before its crests are
    /// found. The voice keeps quiet, but for the buttons that try it.
    func show(_ screen: String) {
        guard let path = Path(demoPoints()) else { return }
        // No survey has heights for an invented road, so these are invented too: metres along the road, up and wide.
        let hills = [(600.0, 30.0, 400.0), (1640, 3, 45), (2560, 3, 45), (2900, 70, 900), (3230, 3, 45)]
        let heights = heightPoints(path).indices.map { i in
            hills.reduce(500) { $0 + $1.1 * exp(-pow((Double(i) * 10 - $1.0) / $1.2, 2)) }
        }
        let corners = findCorners(path)
        var route = Route(
            name: "Summit Lodge", kind: .destination, path: path, corners: corners,
            crests: findCrests(path, heights), turns: showTurns(path, corners), duration: 280)
        plan = Plan(
            title: route.name, kind: route.kind,
            options: [
                .init(id: 0, label: "Quickest", route: route, heights: heights),
                .init(id: 1, label: "Most winding", route: route, heights: heights),
            ],
            selected: 1)
        crestSearch = .found
        voice.isEnabled = false
        let words = screen.split(separator: "-")
        if words.contains("offline") {
            for i in plan!.options.indices { (plan!.options[i].heights, plan!.options[i].route.crests) = ([], []) }
            crestSearch = .waiting
        }
        switch words.first {
        case "words": showsWords = true
        case "live": previewsLive = true
        case "settings": self.path = [.settings]
        case "route": self.path = [.route]
        case "notes": self.path = [.route, .notes]
        case "edit":
            showsEditor = true
            self.path = [.route, .notes]
        case "failed": planning = .failed(.noLoop)
        case "car" where words.contains("route"):
            previewsCar = true
            self.path = [.route]
        case "car" where words.contains("home"): previewsCar = true
        case "drive", "car":
            previewsCar = words.first == "car"
            route.kind = .demo
            if words.contains("wide") {
                let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
                scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
            if words.allSatisfy({ ["drive", "car", "wide"].contains($0) }) { startDemo(on: route) } else { hold(route, words) }
        case "finish":
            var stats = Drive.Stats()
            (stats.distance, stats.time, stats.called) = (3770, 274, corrected(route).calledCorners.count)
            summary = Summary(
                route: corrected(route), corners: stats.called, finished: true, stats: stats, recording: Recording(route, .numeric))
        default: break
        }
    }

    /// Junctions on the demo road, which has none: its square is one, and there are some on the straights.
    private func showTurns(_ path: PaceNotesCore.Path, _ corners: [Corner]) -> [Turn] {
        func turn(_ way: Way, _ round: Int? = nil, _ road: String?, _ entry: Double, _ exit: Double, _ own: [String] = []) -> Turn {
            let place = path.place(at: entry)
            return Turn(
                id: "turn\(Int(entry))", way: way, roundabout: round, road: road, entry: entry, exit: exit,
                at: place.point, heading: place.heading, corners: own)
        }
        let square = corners.first { $0.shape == .square }
        return [
            square.map { turn($0.dir == .left ? .left : .right, nil, "Old Summit Rd", $0.entry, $0.exit, [$0.id]) },
            turn(.keepRight, nil, "Elk Mountain Scenic Hwy", 60, 60),
            turn(.finish, nil, nil, path.length, path.length),
        ].compactMap { $0 }.sorted { $0.entry < $1.entry }
    }

    /// What the live display is sent at a few places on the demo road, and when notes are paused.
    func liveSamples() -> [LiveDrive.ContentState] {
        guard let planned = plan?.route else { return [] }
        let route = corrected(planned)
        let drive = Drive(route)
        var (car, view, ticks) = (SimCar(route), Drive.View(), 0)
        var samples: [LiveDrive.ContentState] = []
        for place in [30, 700, 1560, 2200, route.path.length - 60] {
            while view.s < place, let fix = car.step(0.1) {
                view = drive.step(time: fix.time, fix: ticks % 10 == 0 ? fix : nil)
                ticks += 1
            }
            samples.append(.init(view, on: route, nil))
        }
        view.next = []
        samples.append(.init(view, on: route, nil))
        for status in [Drive.Status.off, .wrongWay, .weakGPS] {
            samples.append(.init(view, on: route, Pause(status, hasSetOff: true, isRerouting: false)))
        }
        return samples
    }

    /// The demo held still, to look at: `drive-1560` that many metres along, `drive-ready` before it sets off,
    /// `drive-1560-off` with its notes paused.
    private func hold(_ route: Route, _ words: [Substring]) {
        begin(route)
        let route = driving ?? route
        ticker?.invalidate()
        let place = words.lazy.compactMap { Double($0) }.first ?? 0
        var car = SimCar(route)
        var ticks = 0
        repeat {
            guard let drive, let fix = car.step(0.1) else { break }
            view = drive.step(time: fix.time, fix: ticks % 10 == 0 ? fix : nil)
            ticks += 1
        } while view.s < place
        accuracy = 40
        let paused: [Substring: Drive.Status] = [
            "waiting": .waiting, "lost": .locating, "weak": .weakGPS, "off": .off, "wrong": .wrongWay, "finish": .finished,
        ]
        guard let status = words.lazy.compactMap({ paused[$0] }).first else { return }
        view.status = status
        view.next = []
        if status == .waiting { view.point = nil }
    }
    #endif
}
