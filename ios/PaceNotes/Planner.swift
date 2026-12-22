import Foundation
import PaceNotesCore

/// A choice of roads to drive.
struct Plan {
    struct Option: Identifiable {
        let id: Int
        var label: String
        var route: Route
    }

    var title: String
    var kind: Route.Kind
    var options: [Option]
    var selected: Int

    var route: Route { options[selected].route }
}

/// Finds roads and turns them into routes with notes.
struct Planner {
    private static let farthest = 500_000.0 // metres; a match beyond this is probably the wrong one
    private static let bearings = [0.0, 90, 180, 270]

    let roads = Roads()

    func destination(_ place: Place, from start: Point, preferWinding: Bool) async throws -> Plan {
        let away = distance(start, place.point)
        if away < 100 { throw PlanIssue.alreadyThere }
        if away > Self.farthest { throw PlanIssue.tooFar }

        let found = try await roads.routes(from: start, to: place.point, alternatives: true)
        let routes = await prepare(found, name: place.name, kind: .destination)
        if routes.isEmpty { throw PlanIssue.noRoute }

        let best = pickRoute(routes, preferWinding: preferWinding)
        let scores = routes.map(curviness)
        let mostWinding = scores.firstIndex(of: scores.max() ?? 0)
        let options = routes.enumerated().map { i, route in
            let label = i == 0 ? "Quickest" : i == mostWinding ? "Most winding" : "Alternative"
            return Plan.Option(id: i, label: label, route: route)
        }
        return Plan(title: place.name, kind: .destination, options: options, selected: best)
    }

    /// Tries each direction in turn, one request at a time, because Apple limits how
    /// often an app may ask.
    func loop(miles: Int, from start: Point) async throws -> Plan {
        let length = Double(miles) * 1609.344
        let name = "\(miles) mile loop"
        var loops: [Route] = []
        var failure: Error?
        // A random first direction, so that asking again can give a different loop.
        let first = Int.random(in: 0..<Self.bearings.count)
        for i in Self.bearings.indices {
            let bearing = Self.bearings[(first + i) % Self.bearings.count]
            do {
                if let road = try await loopRoad(length, start, bearing) {
                    loops += await prepare([road], name: name, kind: .loop)
                }
            } catch let issue as PlanIssue where issue == .noRoute {
                continue // water or no roads that way
            } catch {
                try Task.checkCancellation()
                failure = error
                break // the connection or Apple's limit; more requests would not help
            }
            if loops.contains(where: { isGood($0, length) }) { break }
        }
        let ranked = rankLoops(loops, targetLength: length).prefix(3)
        if ranked.isEmpty { throw failure ?? PlanIssue.noLoop }

        let options = ranked.enumerated().map { i, index in
            Plan.Option(
                id: i, label: i == 0 ? "Best loop" : "Loop \(i + 1)", route: loops[index])
        }
        return Plan(title: name, kind: .loop, options: options, selected: 0)
    }

    /// MapKit plans from one place to one other, so a loop is legs joined end to end.
    private func loopRoad(_ length: Double, _ start: Point, _ bearing: Double) async throws -> Road? {
        let stops = [start] + loopWaypoints(start, length: length, bearing: bearing) + [start]
        var whole = Road(points: [], length: 0, duration: 0)
        for (from, to) in zip(stops, stops.dropFirst()) {
            // Start from where the last leg really ended, not where it was sent.
            let from = whole.points.last ?? from
            guard let leg = try await roads.routes(from: from, to: to, avoidHighways: true).first else { return nil }
            whole.points += leg.points
            whole.length += leg.length
            whole.duration += leg.duration
            if whole.length > length * maxLoop * 1.5 { return nil } // trimming will not save it
        }
        // Each leg ignores which way the car arrived, so there-and-back spurs are normal.
        whole.points = trimSpurs(whole.points)
        return whole
    }

    private func isGood(_ route: Route, _ length: Double) -> Bool {
        abs(route.path.length / length - 1) < 0.25 && retraced(route.path) < 0.15 && curviness(route) > 40
    }

    /// Finding corners takes a moment on a long road, so it happens off the main thread.
    private func prepare(_ roads: [Road], name: String, kind: Route.Kind) async -> [Route] {
        await Task.detached(priority: .userInitiated) {
            roads.compactMap { road in
                Path(road.points).map { path in
                    Route(
                        name: name, kind: kind, path: path, corners: findCorners(path),
                        duration: road.length > 0 ? road.duration * path.length / road.length : nil)
                }
            }
        }.value
    }
}
