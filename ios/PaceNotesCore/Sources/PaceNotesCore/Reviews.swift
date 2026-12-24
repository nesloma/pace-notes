import Foundation

private let matchDistance = 25.0 // metres
private let matchTurn = 45.0 // degrees
// Two apexes in a tight S can be under matchDistance apart, so saving one
// replaces an older review only when they are clearly the same apex.
private let sameApexDistance = 10.0 // metres
private let maxRemark = 80
private let gentlestShapeGrade = 2 // hairpins and squares are never gentler than this

/// What the driver changed about a generated note. Nil means "as generated".
public struct Changes: Codable, Equatable, Sendable {
    /// Whether to set a shape, and which: a corner can also be told it has none.
    public enum ShapeChange: Equatable, Sendable { case none, to(Shape) }

    public var dir: Direction?
    public var grade: Int?
    public var shape: ShapeChange?
    public var remark: String?
    public var muted: Bool?

    public init(
        dir: Direction? = nil, grade: Int? = nil, shape: ShapeChange? = nil,
        remark: String? = nil, muted: Bool? = nil
    ) {
        self.dir = dir
        self.grade = grade.map { min(6, max(1, $0)) }
        self.shape = shape
        self.muted = muted
        let words = (remark ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.remark = words.isEmpty ? nil : String(words.prefix(maxRemark))
    }

    public var isEmpty: Bool { self == Changes() }

    private enum Key: String, CodingKey { case dir, grade, shape, remark, muted }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        var shape: ShapeChange?
        if values.contains(.shape) {
            shape = try values.decodeIfPresent(Shape.self, forKey: .shape).map { .to($0) } ?? ShapeChange.none
        }
        self.init(
            dir: try values.decodeIfPresent(Direction.self, forKey: .dir),
            grade: try values.decodeIfPresent(Int.self, forKey: .grade),
            shape: shape,
            remark: try values.decodeIfPresent(String.self, forKey: .remark),
            muted: try values.decodeIfPresent(Bool.self, forKey: .muted))
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encodeIfPresent(dir, forKey: .dir)
        try values.encodeIfPresent(grade, forKey: .grade)
        switch shape {
        case nil: break
        case ShapeChange.none?: try values.encodeNil(forKey: .shape)
        case .to(let shape)?: try values.encode(shape, forKey: .shape)
        }
        try values.encodeIfPresent(remark, forKey: .remark)
        try values.encodeIfPresent(muted, forKey: .muted)
    }
}

/// A correction. It belongs to a place and a direction of travel, not to a corner
/// id, so it reappears on any later route round the same bend.
public struct Review: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case crest, turn }
    /// Nil for a corner's; there are none of turns. Of a crest's changes only `muted` counts.
    public var kind: Kind?
    public var at: Point
    public var heading: Double
    public var changes: Changes

    public init(_ note: some Note, _ changes: Changes) {
        kind = note.kind
        at = note.at
        heading = note.heading
        self.changes = changes
    }
}

/// New crests, with `muted` set.
public func reviewCrests(_ crests: [Crest], _ reviews: [Review]) -> [Crest] {
    crests.map { crest in
        var crest = crest
        crest.muted = reviewFor(reviews, crest)?.changes.muted ?? false
        return crest
    }
}

/// Corners with corrections applied. Expects corners as generated.
public func applyReviews(_ corners: [Corner], _ reviews: [Review]) -> [Corner] {
    // Each review goes to its nearest corner only, but to every pass if the route
    // takes that corner more than once. If two want the same corner, the closer
    // wins, then the more recently saved.
    var winners = [Int: (review: Review, metres: Double)]()
    for review in reviews {
        guard let match = nearest(corners, review) else { continue }
        let nearestCorner = corners[match.index]
        for (i, corner) in corners.enumerated()
        where corner.dir == nearestCorner.dir && isSameApex(corner, nearestCorner) {
            if let winner = winners[i], match.metres > winner.metres { continue }
            winners[i] = (review, match.metres)
        }
    }
    return corners.enumerated().map { i, corner in
        winners[i].map { correct(corner, $0.review.changes) } ?? corner
    }
}

/// `reviews` with `review` added, replacing any earlier one for the same apex.
public func putReview(_ reviews: [Review], _ review: Review) -> [Review] {
    reviews.filter { !isSameApex($0, review) } + [review]
}

/// `reviews` without the corner's or the crest's review.
public func removeReview(_ reviews: [Review], _ corner: some Note) -> [Review] {
    let match = nearest(reviews, corner)
    return reviews.enumerated()
        .filter { $0.offset != match?.index && !isSameApex($0.element, corner) }
        .map(\.element)
}

private func reviewFor(_ reviews: [Review], _ corner: some Note) -> Review? {
    nearest(reviews, corner).map { reviews[$0.index] }
}

/// The nearest item of the same kind as `place` that faces the same way.
private func nearest(_ items: [some Placed], _ place: some Placed) -> (index: Int, metres: Double)? {
    var best: (index: Int, metres: Double)?
    for (index, item) in items.enumerated() where item.kind == place.kind {
        if abs(turnBetween(item.heading, place.heading)) > matchTurn { continue }
        let metres = distance(item.at, place.at)
        if metres <= matchDistance && metres < best?.metres ?? .infinity { best = (index, metres) }
    }
    return best
}

/// What a review can be compared with: a note, or another review.
public protocol Placed {
    var kind: Review.Kind? { get }
    var at: Point { get }
    var heading: Double { get }
}
extension Corner { public var kind: Review.Kind? { nil } }
extension Crest { public var kind: Review.Kind? { .crest } }
extension Turn { public var kind: Review.Kind? { .turn } }
extension Review: Placed {}

private func isSameApex(_ a: some Placed, _ b: some Placed) -> Bool {
    a.kind == b.kind && distance(a.at, b.at) <= sameApexDistance
        && abs(turnBetween(a.heading, b.heading)) <= matchTurn
}

/// Applies changes so the result still makes sense as a corner.
private func correct(_ generated: Corner, _ changes: Changes) -> Corner {
    var corner = generated
    corner.reviewed = true
    corner.dir = changes.dir ?? corner.dir
    corner.remark = changes.remark
    corner.muted = changes.muted ?? false
    if changes.grade == nil && changes.shape == nil { return corner }

    corner.grade = changes.grade ?? corner.grade
    switch changes.shape {
    case .to(let shape)?: corner.shape = shape
    case Changes.ShapeChange.none?: corner.shape = nil
    case nil: if corner.grade > gentlestShapeGrade { corner.shape = nil }
    }

    if corner.shape != nil {
        if changes.grade == nil { corner.grade = corner.tightGrade }
        corner.grade = min(corner.grade, gentlestShapeGrade)
        corner.change = nil
    } else if let change = corner.change {
        let sensible = change.kind == .tightens ? change.grade < corner.grade : change.grade > corner.grade
        if !sensible { corner.change = nil }
    }
    corner.tightGrade = corner.change?.kind == .tightens ? corner.change!.grade : corner.grade
    // Call timing uses the radius, so it has to agree with the grade.
    if gradeForRadius(corner.radius) != corner.tightGrade {
        let tighter = corner.tightGrade > 1 ? gradeRadii[corner.tightGrade - 2] + 1 : 1
        corner.radius = clamp(corner.radius, tighter, gradeRadii[corner.tightGrade - 1])
    }
    return corner
}
