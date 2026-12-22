import MapKit
import Observation
import PaceNotesCore
import UIKit

/// The app's state, and everything a person can do to it.
@MainActor @Observable
final class AppModel {
    enum Screen: Hashable { case route, notes }

    enum Planning: Equatable {
        case destination(String), loop
        case failed(PlanIssue)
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

    // Driving
    private(set) var driving: Route?
    private(set) var view = Drive.View()
    private(set) var accuracy = 0.0
    private(set) var summary: Summary?

    var preferences: Preferences {
        didSet {
            store.preferences = preferences
            voice.isEnabled = preferences.sound
        }
    }

    private let store = Store()
    private let location = LocationService()
    private let voice = Voice()
    private let planner = Planner()
    private var reviews: [Review]
    private var task: Task<Void, Never>?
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
        makePlan(.loop) { [planner, miles = preferences.loopMiles] start in
            try await planner.loop(miles: miles, from: start)
        }
    }

    func tryAgain() { again?() }

    func cancelPlanning() {
        task?.cancel()
        planning = nil
    }

    func select(_ option: Plan.Option) { plan?.selected = option.id }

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
            } catch {
                if !Task.isCancelled { planning = .failed(error as? PlanIssue ?? .failed) }
            }
        }
    }

    // MARK: Notes

    /// The planned route's corners, with corrections.
    var corners: [Corner] { plan.map { corrected($0.route) } ?? [] }

    func corrected(_ route: Route) -> [Corner] { applyReviews(route.corners, reviews) }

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

    // MARK: Driving

    func startDrive() {
        guard let plan else { return }
        var route = plan.route
        route.corners = corners
        begin(route)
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
        let route = Route(name: "Demo stage", kind: .demo, path: path, corners: findCorners(path))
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
        drive = Drive(route, wording: preferences.wording)
        recording = Recording(route, preferences.wording)
        driving = route
        voice.prepare()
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

    /// Opens a screen with the demo road, for screenshots: `-show route`.
    func show(_ screen: String) {
        guard let path = Path(demoPoints()) else { return }
        let route = Route(name: "Summit Lodge", kind: .destination, path: path, corners: findCorners(path), duration: 280)
        plan = Plan(
            title: route.name, kind: route.kind,
            options: [
                .init(id: 0, label: "Quickest", route: route),
                .init(id: 1, label: "Most winding", route: route),
            ],
            selected: 1)
        switch screen {
        case "route": self.path = [.route]
        case "notes": self.path = [.route, .notes]
        case "edit":
            showsEditor = true
            self.path = [.route, .notes]
        case "failed": planning = .failed(.noLoop)
        case "drive": startDemo()
        case "drive-wide":
            startDemo()
            let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
            scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        case "finish":
            var stats = Drive.Stats()
            (stats.distance, stats.time, stats.called) = (3770, 274, 18)
            summary = Summary(route: route, finished: true, stats: stats, recording: Recording(route, .numeric))
        default: break
        }
    }
    #endif
}
