import Foundation
import PaceNotesCore

/// A choice of roads to drive.
struct Plan {
    struct Option: Identifiable {
        let id: Int
        var label: String
        var route: Route
        /// Metres above the sea, every 10 m along the route, nil where not known. Empty until they are.
        var heights: [Double?] = []
    }

    let id = UUID()
    var title: String
    var kind: Route.Kind
    var options: [Option]
    var selected: Int

    var option: Option { options[selected] }
    var route: Route { option.route }
}

/// Roughly how long a loop to look for.
enum LoopSize: String, Codable, CaseIterable {
    case short, medium, long

    var name: String { rawValue.capitalized }

    var miles: ClosedRange<Int> {
        switch self {
        case .short: 3...25
        case .medium: 25...50
        case .long: 50...75
        }
    }

    var metres: ClosedRange<Double> {
        Double(miles.lowerBound) * 1609.344...Double(miles.upperBound) * 1609.344
    }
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
    func loop(_ size: LoopSize, from start: Point) async throws -> Plan {
        let lengths = size.metres
        let middle = (lengths.lowerBound + lengths.upperBound) / 2
        var aim = middle
        let name = "\(size.name) loop"
        var loops: [Route] = []
        var failure: Error?
        // A random first direction, so that asking again can give a different loop.
        let first = Int.random(in: 0..<Self.bearings.count)
        for i in Self.bearings.indices {
            let bearing = Self.bearings[(first + i) % Self.bearings.count]
            do {
                let road = try await loopRoad(aim, start, bearing, longest: lengths.upperBound * 2)
                guard let road, let route = await prepare([road], name: name, kind: .loop).first else { continue }
                loops.append(route)
                // Water and hills make for detours. If this loop is too long, aim for less the next way.
                if !lengths.contains(route.path.length) {
                    aim = min(max(aim * middle / route.path.length, middle / 2), middle * 1.5)
                }
            } catch let issue as PlanIssue where issue == .noRoute || issue == .failed {
                continue // water or no roads that way; of a point at sea Apple says only that it failed
            } catch {
                try Task.checkCancellation()
                failure = error
                break // the connection or Apple's limit; more requests would not help
            }
            if loops.contains(where: { isGood($0, lengths) }) { break }
        }
        let ranked = rankLoops(loops, lengths: lengths).prefix(3)
        if ranked.isEmpty { throw failure ?? PlanIssue.noLoop }

        let options = ranked.enumerated().map { i, index in
            Plan.Option(
                id: i, label: i == 0 ? "Best loop" : "Loop \(i + 1)", route: loops[index])
        }
        return Plan(title: name, kind: .loop, options: options, selected: 0)
    }

    /// MapKit plans from one place to one other, so a loop is legs joined end to end.
    private func loopRoad(
        _ length: Double, _ start: Point, _ bearing: Double, longest: Double
    ) async throws -> Road? {
        let stops = [start] + loopWaypoints(start, length: length, bearing: bearing) + [start]
        var legs: [Road] = []
        for (from, to) in zip(stops, stops.dropFirst()) {
            // Start from where the last leg really ended, not where it was sent.
            let from = legs.last?.points.last ?? from
            guard let leg = try await roads.routes(from: from, to: to, avoidHighways: true).first else { return nil }
            // Apple may still start on another road nearby. Then end the last leg on that road instead.
            if let last = legs.last, !meet(last, leg) {
                let moved = try await roads.routes(from: last.points[0], to: leg.points[0], avoidHighways: true).first
                guard let moved, meet(moved, leg), legs.count < 2 || meet(legs[legs.count - 2], moved) else { return nil }
                legs[legs.count - 1] = moved
            }
            legs.append(leg)
            // Cutting the U-turns will not save it.
            if legs.map(\.length).reduce(0, +) > longest { return nil }
        }
        return Road(
            points: joinLegs(legs.map(\.points)),
            length: legs.map(\.length).reduce(0, +),
            duration: legs.map(\.duration).reduce(0, +),
            directions: legs.flatMap(\.directions))
    }

    /// A way back to a route that was left at `s`, and then the rest of it. If there is none, straight to where it ends.
    func rejoin(_ route: Route, after s: Double, from here: Point) async throws -> Route {
        let end = route.path.length
        let place = rejoinPlace(route.path, from: here, after: s)
        for at in place < end ? [place, end] : [end] {
            guard let road = try await roads.routes(from: here, to: route.path.place(at: at).point).first else { continue }
            let joined = await Task.detached(priority: .userInitiated) {
                PaceNotesCore.rejoin(route, at: at, by: road.directions.flatMap { $0 }, road.points)
            }.value
            guard var joined else { continue }
            joined.duration = route.duration.map { road.duration + $0 * (end - at) / end }
            return joined
        }
        throw PlanIssue.noRoute
    }

    private func meet(_ leg: Road, _ next: Road) -> Bool {
        distance(leg.points[leg.points.count - 1], next.points[0]) < 20
    }

    private func isGood(_ route: Route, _ lengths: ClosedRange<Double>) -> Bool {
        lengths.contains(route.path.length) && retraced(route.path) < 0.15 && curviness(route) > 40
    }

    /// Finding corners takes a moment on a long road, so it happens off the main thread.
    private func prepare(_ roads: [Road], name: String, kind: Route.Kind) async -> [Route] {
        await Task.detached(priority: .userInitiated) {
            roads.compactMap { road in
                Path(road.points).map { path in
                    let corners = findCorners(path)
                    return Route(
                        name: name, kind: kind, path: path, corners: corners,
                        turns: findTurns(path, corners, road.directions),
                        duration: road.length > 0 ? road.duration * path.length / road.length : nil)
                }
            }
        }.value
    }
}
