import Foundation

public enum Direction: String, Codable, Sendable { case left = "L", right = "R" }
public enum Shape: String, Codable, Sendable { case hairpin, square }
public enum Wording: String, Codable, Sendable, CaseIterable { case numeric, descriptive }

public struct Change: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case tightens, opens }
    public var kind: Kind
    public var grade: Int

    public init(kind: Kind, grade: Int) {
        self.kind = kind
        self.grade = grade
    }
}

public struct Corner: Codable, Equatable, Identifiable, Sendable {
    /// Unique within one route only.
    public var id: String
    public var dir: Direction
    /// The grade to speak first. 1 is tightest, 6 gentlest.
    public var grade: Int
    /// The tightest part. Use for colour and timing.
    public var tightGrade: Int
    public var shape: Shape?
    public var change: Change?
    public var long: Bool
    /// Degrees turned.
    public var angle: Double
    /// Tightest sustained radius.
    public var radius: Double
    /// Metres along the path.
    public var entry: Double
    public var apex: Double
    public var exit: Double
    /// The apex, and the direction of travel there.
    public var at: Point
    public var heading: Double
    // Set by applyReviews.
    public var reviewed = false
    public var muted = false
    public var remark: String?
}

public struct Route: Sendable {
    public enum Kind: String, Codable, Sendable { case destination, loop, demo }
    public var name: String
    public var kind: Kind
    public var path: Path
    public var corners: [Corner]
    /// Seconds, when known.
    public var duration: Double?

    public init(name: String, kind: Kind, path: Path, corners: [Corner], duration: Double? = nil) {
        self.name = name
        self.kind = kind
        self.path = path
        self.corners = corners
        self.duration = duration
    }
}

/// One GPS reading. `time` is on any steady clock, as long as every caller uses the same one.
public struct Fix: Codable, Equatable, Sendable {
    public var point: Point
    public var accuracy: Double
    public var speed: Double?
    public var heading: Double?
    public var time: Double

    public init(point: Point, accuracy: Double, speed: Double?, heading: Double?, time: Double) {
        self.point = point
        self.accuracy = accuracy
        self.speed = speed
        self.heading = heading
        self.time = time
    }
}
