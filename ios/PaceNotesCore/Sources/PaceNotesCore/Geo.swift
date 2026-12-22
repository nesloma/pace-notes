import Foundation

// Everything in this package is SI: metres, seconds, m/s, and compass degrees
// (0 = north, clockwise).

/// A place on Earth. Coded as [longitude, latitude], as in GeoJSON.
public struct Point: Equatable, Hashable, Sendable, Codable {
    public var longitude: Double
    public var latitude: Double

    public init(longitude: Double, latitude: Double) {
        self.longitude = longitude
        self.latitude = latitude
    }

    public init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        longitude = try values.decode(Double.self)
        latitude = try values.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.unkeyedContainer()
        try values.encode(longitude)
        try values.encode(latitude)
    }
}

let earthRadius = 6_371_008.8

func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
func deg(_ radians: Double) -> Double { radians * 180 / .pi }

func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
    min(high, max(low, value))
}

/// Signed smallest turn from one heading to another, in (-180, 180]. Right is positive.
public func turnBetween(_ from: Double, _ to: Double) -> Double {
    let delta = ((to - from).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    return delta > 180 ? delta - 360 : delta
}

/// Flat-earth offset in metres. Good to well under 0.1% at road scale.
func offset(_ origin: Point, _ point: Point) -> (x: Double, y: Double) {
    let midLatitude = rad((origin.latitude + point.latitude) / 2)
    return (
        x: rad(turnBetween(origin.longitude, point.longitude)) * cos(midLatitude) * earthRadius,
        y: rad(point.latitude - origin.latitude) * earthRadius
    )
}

public func distance(_ a: Point, _ b: Point) -> Double {
    let (x, y) = offset(a, b)
    return hypot(x, y)
}

public func heading(_ a: Point, _ b: Point) -> Double {
    let (x, y) = offset(a, b)
    return (deg(atan2(x, y)) + 360).truncatingRemainder(dividingBy: 360)
}

/// The point `metres` away from `origin` along a compass heading.
public func travel(_ origin: Point, _ compass: Double, _ metres: Double) -> Point {
    let latitude = origin.latitude + deg(metres * cos(rad(compass)) / earthRadius)
    let midLatitude = rad((origin.latitude + latitude) / 2)
    let longitude = origin.longitude + deg(metres * sin(rad(compass)) / (earthRadius * cos(midLatitude)))
    return Point(longitude: longitude, latitude: latitude)
}
