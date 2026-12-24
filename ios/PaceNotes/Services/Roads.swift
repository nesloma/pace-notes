import MapKit
import PaceNotesCore

struct Place {
    var name: String
    var point: Point
}

struct Road {
    var points: [Point]
    var length: Double
    var duration: Double
    /// Written directions. A loop has a list of them for each part that was planned separately.
    var directions: [[RouteStep]] = []
}

/// Search and directions from Apple Maps.
struct Roads {
    /// The best match for typed text.
    func find(_ text: String, near point: Point) async throws -> Place {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(
            center: point.coordinate, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        return try await first(request, name: text)
    }

    /// The place behind a suggestion.
    func find(_ suggestion: MKLocalSearchCompletion) async throws -> Place {
        try await first(MKLocalSearch.Request(completion: suggestion), name: suggestion.title)
    }

    private func first(_ request: MKLocalSearch.Request, name: String) async throws -> Place {
        do {
            guard let item = try await MKLocalSearch(request: request).start().mapItems.first else {
                throw PlanIssue.placeNotFound
            }
            return Place(name: item.name ?? name, point: Point(item.placemark.coordinate))
        } catch {
            throw explain(error, notFound: .placeNotFound)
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
                Road(
                    points: route.polyline.points, length: route.distance, duration: route.expectedTravelTime,
                    directions: [route.steps.map { RouteStep(text: $0.instructions, points: $0.polyline.points) }])
            }
        } catch {
            throw explain(error, notFound: .noRoute)
        }
    }
}

/// What an error from Apple Maps means for the person: a PlanIssue, unless the request was only called off.
func explain(_ error: Error, notFound: PlanIssue) -> Error {
    if error is CancellationError || error is PlanIssue { return error }
    switch (error as? MKError)?.code {
    case .loadingThrottled: return PlanIssue.busy
    case .placemarkNotFound, .directionsNotFound: return notFound
    default: break
    }
    let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
    guard let cause = [error as NSError, underlying].compactMap({ $0 }).first(where: { $0.domain == NSURLErrorDomain })
    else { return PlanIssue.failed }
    return cause.code == NSURLErrorCancelled ? CancellationError() : PlanIssue.offline
}

private extension MKPolyline {
    var points: [Point] {
        var coordinates = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coordinates, range: NSRange(location: 0, length: pointCount))
        return coordinates.map { Point($0) }
    }
}
