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
        struct Hill: Decodable {
            struct Found: Decodable { var id: String; var entry: Double; var at: Point; var heading: Double }
            struct Listed: Decodable, Equatable { var id: String; var crest: Double?; var note: String }
            var name: String
            var points: [Point]
            var heights: [Double?]
            var found: [Found]
            var askedBeside: [Point]
            var heightsBeside: [Double?]
            var crests: [Found]
            var notes: [Listed]
            var review: Review?
            var notesReviewed: [Listed]?
        }
        struct Direction: Decodable { var text: String; var says: Told? }
        struct Directed: Decodable {
            struct Expected: Decodable {
                var turn: Turn
                var note: String
                var early: String

                private enum Key: String, CodingKey { case note, early }

                init(from decoder: Decoder) throws {
                    turn = try Turn(from: decoder)
                    let words = try decoder.container(keyedBy: Key.self)
                    (note, early) = (try words.decode(String.self, forKey: .note), try words.decode(String.self, forKey: .early))
                }
            }
            var name: String
            var points: [Point]
            var legs: [[RouteStep]]
            var turns: [Expected]
            var notes: [String]
        }
        struct Said: Decodable { var time: Double; var s: Double; var text: String }
        struct Changed: Decodable, Equatable { var time: Double; var status: String }
        struct Shown: Decodable { var id: String; var distance: Double; var crest: Double?; var called: Bool }
        struct Board: Decodable { var time: Double; var corners: [Shown] }
        struct Run: Decodable {
            var name: String
            var road: String
            var crests: [Double]
            var fixes: [Fix]
            var busy: [[Double]]
            var calls: [Said]
            var statuses: [Changed]
            var next: [Board]
        }
        var corners: [Road]
        var legs: [Joined]
        var review: Reviewed
        var crests: [Hill]
        var directions: [Direction]
        var turns: [Directed]
        var drives: [Run]
    }

    private let vectors: Vectors = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let data = try! Data(contentsOf: root.appendingPathComponent("spec/vectors.json"))
        return try! JSONDecoder().decode(Vectors.self, from: data)
    }()

    private func route(_ name: String) throws -> Route {
        if let road = vectors.turns.first(where: { $0.name == name }) {
            let path = try XCTUnwrap(Path(road.points))
            let corners = findCorners(path)
            return Route(
                name: name, kind: .destination, path: path, corners: corners, turns: findTurns(path, corners, road.legs))
        }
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

    func testCrests() throws {
        func compare(_ crests: [Crest], _ expected: [Vectors.Hill.Found], _ name: String) {
            XCTAssertEqual(crests.map(\.id), expected.map(\.id), name)
            XCTAssertEqual(crests.map(\.entry), expected.map(\.entry), name)
            XCTAssertEqual(crests.map(\.heading), expected.map(\.heading), name)
            for (crest, expected) in zip(crests, expected) { XCTAssertLessThan(distance(crest.at, expected.at), 0.05, name) }
        }
        for hill in vectors.crests {
            let path = try XCTUnwrap(Path(hill.points))
            XCTAssertEqual(heightPoints(path).count, hill.heights.count, hill.name)
            let found = findCrests(path, hill.heights)
            compare(found, hill.found, hill.name)
            let beside = pointsBeside(path, found)
            XCTAssertEqual(beside.count, hill.askedBeside.count, hill.name)
            for (point, expected) in zip(beside, hill.askedBeside) { XCTAssertLessThan(distance(point, expected), 0.05, hill.name) }
            let crests = confirmCrests(found, hill.heightsBeside)
            compare(crests, hill.crests, hill.name)

            let corners = findCorners(path)
            func list(_ reviews: [Review]) -> [Vectors.Hill.Listed] {
                joinCrests(corners, reviewCrests(crests, reviews)).map {
                    .init(id: $0.id, crest: $0.crest, note: noteFor($0, .numeric))
                }
            }
            XCTAssertEqual(list([]), hill.notes, hill.name)
            guard let review = hill.review, let crest = crests.last else { continue }
            var made = Review(crest, Changes(muted: true))
            made.at = review.at
            XCTAssertEqual(made, review, hill.name)
            XCTAssertEqual(list([review]), hill.notesReviewed, hill.name)
        }
    }

    func testDirections() {
        for direction in vectors.directions {
            XCTAssertEqual(readDirection(direction.text), direction.says, direction.text)
        }
    }

    func testTurns() throws {
        for road in vectors.turns {
            let route = try route(road.name)
            XCTAssertEqual(route.turns.count, road.turns.count, road.name)
            for (turn, expected) in zip(route.turns, road.turns) {
                XCTAssertLessThan(distance(turn.at, expected.turn.at), 0.05, road.name)
                XCTAssertEqual(turn.entry, expected.turn.entry, accuracy: 0.01, road.name)
                XCTAssertEqual(turn.exit, expected.turn.exit, accuracy: 0.01, road.name)
                var same = turn
                (same.at, same.entry, same.exit) = (expected.turn.at, expected.turn.entry, expected.turn.exit)
                XCTAssertEqual(same, expected.turn, road.name)
                XCTAssertEqual(noteFor(turn, .numeric), expected.note, road.name)
                XCTAssertEqual(warningFor(turn, 420), expected.early, road.name)
            }
            XCTAssertEqual(route.notes.map(\.id), road.notes, road.name)
        }
    }

    /// Ten ticks a second from time 0; each fix arrives on the tick matching its time.
    func testDrives() throws {
        for run in vectors.drives {
            var route = try route(run.road)
            route.crests = run.crests.map {
                Crest(id: "crest\(Int($0))", entry: $0, at: route.path.place(at: $0).point, heading: 0)
            }
            let drive = Drive(route)
            var fixes = run.fixes[...]
            var calls: [Vectors.Said] = []
            var statuses: [Vectors.Changed] = []
            var next: [Vectors.Board] = []
            let end = max(run.fixes.last!.time, run.statuses.last!.time, run.calls.last?.time ?? 0)
            for tick in 0...Int((end * 10).rounded(.up)) {
                let time = Double(tick) / 10
                let fix = fixes.first.flatMap { abs($0.time - time) < 0.01 ? $0 : nil }
                if fix != nil { fixes.removeFirst() }
                let busy = run.busy.contains { $0[0] <= time && time <= $0[1] }
                let view = drive.step(time: time, fix: fix, busy: busy)
                if let say = view.say { calls.append(.init(time: time, s: view.s.rounded(), text: say.text)) }
                if view.status.rawValue != statuses.last?.status {
                    statuses.append(.init(time: time, status: view.status.rawValue))
                }
                if tick % 100 == 0, !view.next.isEmpty {
                    next.append(.init(time: time, corners: view.next.map {
                        .init(id: $0.id, distance: $0.distance, crest: $0.crest, called: $0.called)
                    }))
                }
            }
            XCTAssertTrue(fixes.isEmpty, "\(run.name): every fix was delivered")
            XCTAssertEqual(statuses, run.statuses, run.name)
            XCTAssertEqual(calls.map(\.text), run.calls.map(\.text), run.name)
            for (call, expected) in zip(calls, run.calls) {
                XCTAssertEqual(call.time, expected.time, accuracy: 0.11, "\(run.name): \(call.text)")
                XCTAssertEqual(call.s, expected.s, accuracy: 3, "\(run.name): \(call.text)")
            }
            XCTAssertEqual(next.map(\.time), run.next.map(\.time), run.name)
            for (board, wanted) in zip(next, run.next) {
                XCTAssertEqual(board.corners.map(\.id), wanted.corners.map(\.id), "\(run.name) at \(board.time) s")
                for (shown, expected) in zip(board.corners, wanted.corners) {
                    let place = "\(run.name): \(shown.id) at \(board.time) s"
                    XCTAssertEqual(shown.called, expected.called, place)
                    XCTAssertEqual(shown.distance, expected.distance, accuracy: 1, place)
                    XCTAssertEqual(shown.crest == nil, expected.crest == nil, place)
                    XCTAssertEqual(shown.crest ?? 0, expected.crest ?? 0, accuracy: 1, place)
                }
            }
        }
    }

    /// The original engine's demo car made the fixes of the first drive.
    func testDemoCarDrivesTheSame() throws {
        var car = SimCar(try route("demo stage"))
        var tick = 0
        for expected in vectors.drives[0].fixes {
            var fix: Fix?
            while Double(tick) / 10 <= expected.time {
                fix = car.step(0.1)
                tick += 1
            }
            let got = try XCTUnwrap(fix)
            XCTAssertLessThan(distance(got.point, expected.point), 0.05, "at \(expected.time) s")
            XCTAssertEqual(got.speed!, expected.speed!, accuracy: 0.006, "at \(expected.time) s")
        }
    }

    func testDemoStageMatches() throws {
        let points = demoPoints()
        let expected = try route("demo stage").path.points
        XCTAssertEqual(points.count, expected.count)
        for (a, b) in zip(points, expected) { XCTAssertLessThan(distance(a, b), 0.05) }
    }
}
