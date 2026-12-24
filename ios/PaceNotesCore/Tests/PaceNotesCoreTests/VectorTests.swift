import XCTest
@testable import PaceNotesCore

/// spec/vectors.json holds the original engine's exact answers. This one must agree.
final class VectorTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Expected: Decodable {
            var corner: Corner
            var notes: [String: String]

            private enum Key: String, CodingKey {
                case id, dir, grade, tightGrade, shape, change, long, angle, radius
                case entry, apex, exit, at, heading, notes
            }

            init(from decoder: Decoder) throws {
                corner = try Corner(from: decoder)
                notes = try decoder.container(keyedBy: Key.self).decode([String: String].self, forKey: .notes)
            }
        }
        struct Road: Decodable { var name: String; var points: [Point]; var corners: [Expected] }
        struct Joined: Decodable { var name: String; var legs: [[Point]]; var points: [Point] }
        struct Reviewed: Decodable { var road: String; var review: Review; var note: String }
        struct Said: Decodable { var time: Double; var s: Double; var text: String }
        struct Changed: Decodable, Equatable { var time: Double; var status: String }
        struct Run: Decodable {
            var name: String
            var road: String?
            var fixes: [Fix]
            var calls: [Said]
            var statuses: [Changed]
        }
        var corners: [Road]
        var legs: [Joined]
        var review: Reviewed
        var drives: [Run]
    }

    private let vectors: Vectors = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let data = try! Data(contentsOf: root.appendingPathComponent("spec/vectors.json"))
        return try! JSONDecoder().decode(Vectors.self, from: data)
    }()

    private func route(_ name: String) throws -> Route {
        let road = try XCTUnwrap(vectors.corners.first { $0.name == name })
        let path = try XCTUnwrap(Path(road.points))
        return Route(name: name, kind: .demo, path: path, corners: findCorners(path))
    }

    func testJoiningLegs() {
        for road in vectors.legs {
            let points = joinLegs(road.legs)
            XCTAssertEqual(points.count, road.points.count, road.name)
            for (point, expected) in zip(points, road.points) {
                XCTAssertLessThan(distance(point, expected), 0.05, road.name)
            }
        }
    }

    func testCornersAndNotes() throws {
        for road in vectors.corners {
            let corners = findCorners(try XCTUnwrap(Path(road.points)))
            XCTAssertEqual(corners.count, road.corners.count, road.name)
            for (corner, expected) in zip(corners, road.corners) {
                XCTAssertLessThan(distance(corner.at, expected.corner.at), 0.05, road.name)
                var same = corner
                same.at = expected.corner.at
                XCTAssertEqual(same, expected.corner, road.name)
                for wording in Wording.allCases {
                    XCTAssertEqual(noteFor(corner, wording), expected.notes[wording.rawValue], road.name)
                }
            }
        }
    }

    func testReview() throws {
        let corners = applyReviews(try route(vectors.review.road).corners, [vectors.review.review])
        XCTAssertEqual(noteFor(corners[0], .numeric), vectors.review.note)
    }

    /// Ten ticks a second from time 0; each fix arrives on the tick matching its time.
    func testDrives() throws {
        for run in vectors.drives {
            let drive = Drive(try route(run.road ?? "demo stage"))
            var fixes = run.fixes[...]
            var calls: [Vectors.Said] = []
            var statuses: [Vectors.Changed] = []
            let end = max(run.fixes.last!.time, run.statuses.last!.time, run.calls.last?.time ?? 0)
            for tick in 0...Int((end * 10).rounded(.up)) {
                let time = Double(tick) / 10
                let fix = fixes.first.flatMap { abs($0.time - time) < 0.01 ? $0 : nil }
                if fix != nil { fixes.removeFirst() }
                let view = drive.step(time: time, fix: fix)
                if let say = view.say { calls.append(.init(time: time, s: view.s.rounded(), text: say.text)) }
                if view.status.rawValue != statuses.last?.status {
                    statuses.append(.init(time: time, status: view.status.rawValue))
                }
            }
            XCTAssertTrue(fixes.isEmpty, "\(run.name): every fix was delivered")
            XCTAssertEqual(statuses, run.statuses, run.name)
            XCTAssertEqual(calls.map(\.text), run.calls.map(\.text), run.name)
            for (call, expected) in zip(calls, run.calls) {
                XCTAssertEqual(call.time, expected.time, accuracy: 0.11, "\(run.name): \(call.text)")
                XCTAssertEqual(call.s, expected.s, accuracy: 3, "\(run.name): \(call.text)")
            }
        }
    }

    func testDemoStageMatches() throws {
        let points = demoPoints()
        let expected = try route("demo stage").path.points
        XCTAssertEqual(points.count, expected.count)
        for (a, b) in zip(points, expected) { XCTAssertLessThan(distance(a, b), 0.05) }
    }
}
