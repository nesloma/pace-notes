import XCTest
@testable import PaceNotesCore

/// A route of three sides of a square, 1 km each, with a turn at both corners of it: north, then east, then south.
final class RejoinTests: XCTestCase {
    private let start = Point(longitude: -82.5, latitude: 35.5)

    private func road(_ legs: [(heading: Double, metres: Double)], from start: Point) -> [Point] {
        var points = [start]
        for leg in legs {
            let from = points[points.count - 1]
            points += stride(from: 25, through: leg.metres, by: 25).map { travel(from, leg.heading, $0) }
        }
        return points
    }

    private func route() throws -> Route {
        let sides = [(0.0, 1000.0), (90, 1000), (180, 1000)]
        var steps: [RouteStep] = []
        var from = start
        for (side, text) in zip(sides, ["Turn right onto Top Rd", "Turn right onto East Rd", "Arrive"]) {
            let points = road([side], from: from)
            steps.append(RouteStep(text: text, points: points))
            from = points[points.count - 1]
        }
        let path = try XCTUnwrap(Path(road(sides, from: start)))
        let corners = findCorners(path)
        return Route(
            name: "Square", kind: .loop, path: path, corners: corners,
            crests: [Crest(id: "k1", entry: 2600, at: path.place(at: 2600).point, heading: 180)],
            turns: findTurns(path, corners, [steps]))
    }

    func testTheRouteHasItsTurns() throws {
        XCTAssertEqual(try route().turns.map(\.way), [.right, .right, .finish])
    }

    func testPlaceToRejoin() throws {
        let path = try route().path
        // Missed the first turn and went on north: the nearest road ahead is the junction.
        let missed = travel(path.place(at: 1000).point, 0, 200)
        XCTAssertEqual(rejoinPlace(path, from: missed, after: 1000), 1300, accuracy: 60)
        // On a road between the first side and the last: go on to the last rather than all the way back.
        let inside = travel(path.place(at: 2700).point, 270, 100)
        XCTAssertGreaterThan(rejoinPlace(path, from: inside, after: 900), 2700)
        // Close to the end: straight to it.
        XCTAssertEqual(rejoinPlace(path, from: path.place(at: 2500).point, after: 2500), path.length)
    }

    func testRestOfTheRouteKeepsItsNotes() throws {
        let old = try route()
        // 200 m too far north, then east and south onto the top road, 400 m along it.
        let car = travel(old.path.place(at: 1000).point, 0, 200)
        let way = [(90.0, 400.0), (180, 200)]
        let first = road([way[0]], from: car)
        let steps = [
            RouteStep(text: "Turn right onto Link Rd", points: first),
            RouteStep(text: "Turn left onto Top Rd", points: road([way[1]], from: first[first.count - 1])),
            RouteStep(text: "Arrive", points: old.path.slice(from: 1400, to: 1500)),
        ]
        let new = try XCTUnwrap(rejoin(old, at: 1500, by: steps, steps.flatMap(\.points)))
        XCTAssertEqual(new.path.length, 400 + 200 + 1600, accuracy: 15)
        XCTAssertEqual(new.turns.map(\.way), [.right, .left, .right, .finish])
        XCTAssertEqual(new.turns.map(\.road), ["Link Rd", "Top Rd", "East Rd", nil])
        XCTAssertEqual(new.turns.map(\.id), ["turn1", "turn2", "turn3", "turn4"])
        XCTAssertEqual(new.crests.count, 1)
        XCTAssertEqual(new.crests[0].entry, new.path.length - 400, accuracy: 0.01, "as far from the end as it was")
        // Every bend is a junction, so none is called as a corner too.
        XCTAssertEqual(new.corners.count, 3)
        XCTAssertEqual(new.calledCorners.count, 0)
    }

    func testStraightToTheEnd() throws {
        let old = try route()
        let car = travel(old.path.place(at: 2000).point, 90, 300)
        let end = old.path.points[old.path.points.count - 1]
        let first = road([(180, 1000)], from: car)
        let steps = [
            RouteStep(text: "Turn right onto Low Rd", points: first),
            RouteStep(text: "Arrive", points: [first[first.count - 1], end]),
        ]
        let new = try XCTUnwrap(rejoin(old, at: old.path.length, by: steps, steps.flatMap(\.points)))
        XCTAssertEqual(new.turns.map(\.way), [.right, .finish])
        XCTAssertEqual(new.crests, [])
        XCTAssertEqual(new.path.length, 1300, accuracy: 10)
    }

    /// Apple sends the car back the way it came, through the junction it missed.
    func testTurningRoundIsLeftOut() throws {
        let old = try route()
        let junction = old.path.place(at: 1000).point
        let back = road([(180, 200)], from: travel(junction, 0, 200))
        let steps = [
            RouteStep(text: "Turn left onto Top Rd", points: back),
            RouteStep(text: "Arrive", points: old.path.slice(from: 1000, to: 1300)),
        ]
        let new = try XCTUnwrap(rejoin(old, at: 1300, by: steps, steps.flatMap(\.points)))
        XCTAssertEqual(new.turns.map(\.way), [.left, .right, .finish])
        XCTAssertEqual(new.path.length, 200 + 2000, accuracy: 15)
    }

    func testFurtherOnForSomeoneWhoIsNotGoingBack() throws {
        let path = try route().path
        let missed = travel(path.place(at: 400).point, 270, 100)
        XCTAssertEqual(rejoinPlace(path, from: missed, after: 400), 700, accuracy: 60)
        XCTAssertEqual(rejoinPlace(path, from: missed, after: 400, past: 1500), 1900, accuracy: 60)
    }

    func testWhetherARoadGoesOn() {
        let north = road([(0, 200)], from: start)
        XCTAssertTrue(goesOn(north, facing: 350))
        XCTAssertTrue(goesOn(north, facing: 90), "a turn at once is not turning round")
        XCTAssertFalse(goesOn(north, facing: 170))
        XCTAssertTrue(goesOn(north, facing: nil), "a parked car can set off either way")
        XCTAssertTrue(goesOn([start], facing: 170))
    }

    func testASignCanBeSent() throws {
        let sent = try route().turns.map { Sign($0, on: try route().path) } + (1...6).map { Sign(.example(grade: $0)) }
        for sign in sent {
            let data = try JSONEncoder().encode(sign)
            XCTAssertLessThan(data.count, 700, "a Live Activity has 4 KB for two of them")
            let back = try JSONDecoder().decode(Sign.self, from: data)
            XCTAssertEqual(back.road.count, sign.road.count)
            XCTAssertEqual(back.arrow[0].x, sign.arrow[0].x, accuracy: 0.05)
            XCTAssertEqual(back.ball.y, sign.ball.y, accuracy: 0.05)
            XCTAssertEqual(back.others.count, sign.others.count)
        }
    }
}
