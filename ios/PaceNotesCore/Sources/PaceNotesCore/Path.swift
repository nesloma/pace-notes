import Foundation

/// A polyline measured by `s`, the distance in metres from its start.
public struct Path: Sendable {
    public let points: [Point]
    /// Metres from the start to each point.
    public let s: [Double]
    /// Compass heading of each segment.
    public let headings: [Double]
    public var length: Double { s[s.count - 1] }
}
