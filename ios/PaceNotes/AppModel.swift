import MapKit
import Observation
import PaceNotesCore
import UIKit

/// The app's state, and everything a person can do to it.
@MainActor @Observable
final class AppModel {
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
        var route: Route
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
    private var reviews: [Review]
    private var task: Task<Void, Never>?
    private var crestTask: Task<Void, Never>?
    private var again: (() -> Void)?
    private var drive: Drive?
    private var ticker: Timer?
    private var newFix: Fix?
    private var recording: Recording?

    init() {
        preferences = store.preferences
        reviews = store.reviews
        voice.isEnabled = preferences.sound
    }

    // MARK: Planning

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

    /// The planned route's corners and crests in the order of the road, with corrections.
    var notes: [any Note] {
        guard let route = plan.map({ corrected($0.route) }) else { return [] }
        return joinCrests(route.corners, route.crests)
    }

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
        begin(corrected(plan.route))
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
        var car = SimCar(route)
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
        summary = Summary(
            route: driving, finished: view.status == .finished, stats: view.stats,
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
        view = Drive.View()
        drive = Drive(route, wording: preferences.wording, seconds: voice.seconds)
        recording = Recording(route, preferences.wording)
        driving = route
        voice.start()
        UIApplication.shared.isIdleTimerDisabled = true
        startTicker {}
    }

    private func endDrive() {
        ticker?.invalidate()
        ticker = nil
        location.stop()
        voice.stop()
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
        if view.status == .finished && !voice.isBusy { stopDrive() }
    }

    #if DEBUG
    private(set) var showsEditor = false
    private(set) var showsWords = false

    /// Opens a screen with the demo road, for screenshots: `-show route`, or `route-offline` before its crests are
    /// found. The voice keeps quiet, but for the buttons that try it.
    func show(_ screen: String) {
        guard let path = Path(demoPoints()) else { return }
        // No survey has heights for an invented road, so these are invented too: metres along the road, up and wide.
        let hills = [(600.0, 30.0, 400.0), (1640, 3, 45), (2560, 3, 45), (2900, 70, 900), (3230, 3, 45)]
        let heights = heightPoints(path).indices.map { i in
            hills.reduce(500) { $0 + $1.1 * exp(-pow((Double(i) * 10 - $1.0) / $1.2, 2)) }
        }
        var route = Route(
            name: "Summit Lodge", kind: .destination, path: path, corners: findCorners(path),
            crests: findCrests(path, heights), duration: 280)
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
        case "settings": self.path = [.settings]
        case "route": self.path = [.route]
        case "notes": self.path = [.route, .notes]
        case "edit":
            showsEditor = true
            self.path = [.route, .notes]
        case "failed": planning = .failed(.noLoop)
        case "drive":
            route.kind = .demo
            route = corrected(route)
            if words.contains("wide") {
                let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
                scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
            if words.allSatisfy({ ["drive", "wide"].contains($0) }) { startDemo(on: route) } else { hold(route, words) }
        case "finish":
            var stats = Drive.Stats()
            (stats.distance, stats.time, stats.called) = (3770, 274, 18)
            summary = Summary(route: corrected(route), finished: true, stats: stats, recording: Recording(route, .numeric))
        default: break
        }
    }

    /// The demo held still, to look at: `drive-1560` that many metres along, `drive-ready` before it sets off,
    /// `drive-1560-off` with its notes paused.
    private func hold(_ route: Route, _ words: [Substring]) {
        begin(route)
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
