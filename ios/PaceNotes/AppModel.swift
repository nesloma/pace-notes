import Observation
import PaceNotesCore
import UIKit

/// The app's state, and everything a person can do to it.
@MainActor @Observable
final class AppModel {
    enum Planning: Equatable {
        case searching
        /// Share of directions tried, 0 to 1.
        case findingLoop(Double)
    }

    struct Summary {
        var name: String
        var finished: Bool
        var stats: Drive.Stats
        var recording: Recording?
    }

    // Planning
    private(set) var planning: Planning?
    private(set) var places: [Place] = []
    private(set) var plan: Plan?
    var problem: String?
    private(set) var needsLocationSettings = false

    // Driving
    private(set) var driving: Route?
    private(set) var view = Drive.View()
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

    /// One clear match goes straight to its routes; otherwise the person picks from `places`.
    func search(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        work(.searching) { [self] in
            let start = Point(try await location.currentPlace())
            let found = try await planner.roads.search(text, near: start)
            try Task.checkCancellation()
            if found.count == 1 {
                plan = try await planner.destination(found[0], from: start, preferWinding: preferences.prefersWinding)
            } else {
                places = found
            }
        }
    }

    func choose(_ place: Place) {
        work(.searching) { [self] in
            let start = Point(try await location.currentPlace())
            let found = try await planner.destination(place, from: start, preferWinding: preferences.prefersWinding)
            try Task.checkCancellation()
            plan = found
        }
    }

    func findLoop(metres: Double) {
        work(.findingLoop(0)) { [self] in
            let start = Point(try await location.currentPlace())
            let found = try await planner.loop(metres, from: start) { planning = .findingLoop($0) }
            try Task.checkCancellation()
            plan = found
        }
    }

    func cancelPlanning() {
        task?.cancel()
        task = nil
        planning = nil
    }

    func select(_ option: Plan.Option) { plan?.selected = option.id }

    func closePlan() { plan = nil }

    private func work(_ kind: Planning, _ body: @escaping @MainActor () async throws -> Void) {
        task?.cancel()
        places = []
        problem = nil
        needsLocationSettings = false
        planning = kind
        task = Task {
            do {
                try await body()
            } catch {
                if !Task.isCancelled { report(error) }
            }
            // A newer request may already be showing its own progress.
            if !Task.isCancelled { planning = nil }
        }
    }

    private func report(_ error: Error) {
        problem = error.localizedDescription
        if case LocationProblem.denied = error { needsLocationSettings = true }
    }

    // MARK: Notes

    /// The planned route's corners, with corrections.
    var corners: [Corner] { plan.map { applyReviews($0.route.corners, reviews) } ?? [] }

    func generated(_ id: String) -> Corner? { plan?.route.corners.first { $0.id == id } }

    /// Makes the corner's note what `edited` says. Values the same as the map's are not stored.
    func save(_ edited: Corner) {
        guard let original = generated(edited.id) else { return }
        let changes = Changes(
            dir: edited.dir == original.dir ? nil : edited.dir,
            grade: edited.grade == original.grade ? nil : edited.grade,
            shape: edited.shape == original.shape ? nil : edited.shape.map { .to($0) } ?? Changes.ShapeChange.none,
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

    // MARK: Driving

    func startDrive() {
        guard let plan else { return }
        var route = plan.route
        route.corners = corners
        problem = nil
        task?.cancel()
        task = Task {
            do {
                begin(route)
                try await location.start(
                    onFix: { [weak self] in self?.newFix = $0 },
                    onDenied: { [weak self] in
                        self?.stopDrive()
                        self?.report(LocationProblem.denied)
                    })
                // Stopped while permission was being asked for.
                if driving == nil { location.stop() }
            } catch {
                endDrive()
                report(error)
            }
        }
    }

    func startDemo() {
        cancelPlanning()
        guard let path = Path(demoPoints()) else { return }
        let route = Route(name: "Demo road", kind: .demo, path: path, corners: findCorners(path))
        begin(route)
        var car = SimCar(route)
        let started = now()
        var ticks = 0
        startTicker { [weak self] in
            var fix = car.step(0.1)
            fix?.time += started
            ticks += 1
            if ticks % 10 == 1 { self?.newFix = fix }
        }
    }

    func stopDrive() {
        guard let driving else { return }
        let worthSaving = driving.kind != .demo && (recording?.fixes.count ?? 0) > 1
        summary = Summary(
            name: driving.name, finished: view.status == .finished, stats: view.stats,
            recording: worthSaving ? recording : nil)
        endDrive()
    }

    func closeSummary() {
        summary = nil
        plan = nil
    }

    private func begin(_ route: Route) {
        endDrive()
        summary = nil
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
        if let fix { recording?.add(fix) }
        view = drive.step(time: time, fix: fix, busy: voice.isBusy)
        if let say = view.say {
            voice.say(say.text)
            recording?.said(say.text, time: time, s: view.s)
        }
        if view.status == .finished && !voice.isBusy { stopDrive() }
    }
}
