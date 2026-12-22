import MapKit
import PaceNotesCore

struct Place: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var detail: String
    var point: Point
}

struct Road {
    var points: [Point]
    var length: Double
    var duration: Double
}

enum RoadProblem: LocalizedError {
    case nothingFound(String), noRoute, busy, offline

    var errorDescription: String? {
        switch self {
        case .nothingFound(let text): "Nothing found for “\(text)”."
        case .noRoute: "No road route from here to there."
        case .busy: "Apple Maps is limiting requests. Wait a minute and try again."
        case .offline: "No connection. You need one to plan a route, but not to drive it."
        }
    }
}

/// Search and directions from Apple Maps.
struct Roads {
    func search(_ text: String, near point: Point) async throws -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(
            center: point.coordinate, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        do {
            let found = try await MKLocalSearch(request: request).start().mapItems
            if found.isEmpty { throw RoadProblem.nothingFound(text) }
            return found.map { item in
                Place(name: item.name ?? text, detail: item.placemark.title ?? "", point: Point(item.placemark.coordinate))
            }
        } catch {
            throw explain(error, notFound: .nothingFound(text))
        }
    }

    /// Roads from one point to another, quickest first. MapKit has no stops along the way:
    /// a loop is several of these joined together.
    func routes(from start: Point, to end: Point, alternatives: Bool = false, avoidHighways: Bool = false) async throws -> [Road] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end.coordinate))
        request.transportType = .automobile
        request.requestsAlternateRoutes = alternatives
        request.highwayPreference = avoidHighways ? .avoid : .any
        do {
            return try await MKDirections(request: request).calculate().routes.map { route in
                Road(points: route.polyline.points, length: route.distance, duration: route.expectedTravelTime)
            }
        } catch {
            throw explain(error, notFound: .noRoute)
        }
    }

    private func explain(_ error: Error, notFound: RoadProblem) -> Error {
        if error is CancellationError || error is RoadProblem { return error }
        switch (error as? MKError)?.code {
        case .loadingThrottled: return RoadProblem.busy
        case .placemarkNotFound, .directionsNotFound: return notFound
        default: return RoadProblem.offline
        }
    }
}

private extension MKPolyline {
    var points: [Point] {
        var coordinates = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coordinates, range: NSRange(location: 0, length: pointCount))
        return coordinates.map { Point($0) }
    }
}
