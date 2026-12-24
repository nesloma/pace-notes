import XCTest
@testable import PaceNotesCore

final class DisplayTests: XCTestCase {
    /// The check values in docs/ios-design.md: ball, road end, arrow tip.
    func testSigns() {
        let square = Corner.example(grade: 1).with { $0.shape = .square; $0.angle = 90 }
        let long = Corner.example(grade: 3).with { $0.angle = 110; $0.long = true }
        let cases: [(Corner, [Double])] = [
            (.example(grade: 1), [31.8, 83.0, 68.0, 74.1, 68.6, 92.0]),
            (square, [17.0, 81.7, 77.0, 18.3, 95.0, 18.3]),
            (.example(grade: 2), [17.0, 79.9, 77.2, 29.6, 94.6, 34.2]),
            (.example(grade: 3), [21.6, 83.0, 72.5, 18.0, 90.2, 14.9]),
            (long, [17.0, 78.5, 77.4, 31.6, 94.3, 37.7]),
            (.example(grade: 4), [31.3, 83.0, 63.6, 20.2, 78.9, 10.6]),
            (.example(grade: 5), [37.8, 83.0, 58.4, 21.6, 70.0, 7.8]),
            (.example(grade: 6), [42.2, 83.0, 55.1, 22.4, 63.0, 6.2]),
        ]
        for (corner, expected) in cases {
            for dir in [Direction.right, .left] {
                let sign = Sign(corner.with { $0.dir = dir })
                let spots = [sign.ball, sign.road.last!, sign.arrow[0]]
                let got = spots.flatMap { [dir == .left ? 100 - $0.x : $0.x, $0.y] }
                for (a, b) in zip(got, expected) { XCTAssertEqual(a, b, accuracy: 0.11, corner.id) }
            }
        }
    }

    func testRoadDrawingTurnsTheRightWay() throws {
        let path = try XCTUnwrap(Path(demoPoints()))
        for corner in findCorners(path) {
            let sign = Sign(corner, on: path)
            XCTAssertGreaterThan(sign.ball.y, sign.road.map(\.y).min()!, "\(corner.id): starts at the bottom")
            let half = sign.road.suffix(sign.road.count / 2)
            let middle: Double = half.reduce(0.0) { $0 + $1.x } / Double(half.count)
            XCTAssertEqual(middle > sign.ball.x, corner.dir == .right, corner.id)
        }
    }

    func testTurnSigns() throws {
        let path = try XCTUnwrap(Path(demoPoints()))
        for way in Way.allCases {
            let sign = Sign(turn(way), on: path)
            let tip = sign.arrow[0]
            let bend = sign.road.last { hypot($0.x - tip.x, $0.y - tip.y) > 30 }!
            switch way.side {
            case .left?: XCTAssertLessThan(tip.x, bend.x, way.rawValue)
            case .right?: XCTAssertGreaterThan(tip.x, bend.x, way.rawValue)
            case nil where way == .back: XCTAssertGreaterThan(tip.y, bend.y)
            case nil: XCTAssertEqual(tip.x, bend.x, accuracy: 0.01, way.rawValue)
            }
            for spot in [sign.ball] + sign.road + sign.arrow + sign.others.joined() {
                XCTAssert((0...100).contains(spot.x) && (0...100).contains(spot.y), way.rawValue)
            }
        }
        XCTAssertEqual(Sign(turn(.left), on: path).others.count, 2)
    }

    func testTurnWords() {
        XCTAssertEqual(Way.allCases.map { turn($0).mark }, [
            "Left", "Right", "Straight on", "Turn around", "Exit", "Finish", "Sharp left", "Sharp right", "Bear left",
            "Bear right", "Keep left", "Keep right", "Exit left", "Exit right",
        ])
        XCTAssertEqual(turn(.keepRight).shortMark, "Right")
        XCTAssertEqual(turn(.straight).shortMark, "Ahead")
        XCTAssertEqual(turn(.left, road: "Elm St").rest, "Elm St")
        XCTAssertEqual(turn(.left).rest, "")
        let round = turn(.left, roundabout: 3, road: "A367")
        XCTAssertEqual([round.mark, round.shortMark, round.rest], ["3rd exit", "3rd", "Roundabout, A367"])
        XCTAssertEqual(turn(.left, roundabout: 0).mark, "Left")
        XCTAssertEqual(turn(.right).line(.numeric), "Turn right")
    }

    private func turn(_ way: Way, roundabout: Int? = nil, road: String? = nil) -> Turn {
        Turn(
            id: "t", way: way, roundabout: roundabout, road: road, entry: 600, exit: 640,
            at: Point(longitude: 0, latitude: 0), heading: 0)
    }

    func testText() {
        XCTAssertEqual(roadText(94), "90 m")
        XCTAssertEqual(roadText(344), "350 m")
        XCTAssertEqual(roadText(960), "950 m")
        XCTAssertEqual(roadText(994), "0.6 mi")
        XCTAssertEqual(roadText(1290), "0.8 mi")
        XCTAssertEqual(milesText(3770), "2.3 mi")
        XCTAssertEqual(milesText(161_000), "100 mi")
        XCTAssertEqual(durationText(nil), "–")
        XCTAssertEqual(durationText(5), "1 min")
        XCTAssertEqual(durationText(3900), "1 h 05")
        XCTAssertEqual(clockText(274), "4:34")
        XCTAssertEqual(clockText(3847), "1:04:07")
    }

    func testMarks() {
        let tightens = Corner.example(grade: 5).with {
            $0.dir = .left
            $0.change = Change(kind: .tightens, grade: 3)
            $0.tightGrade = 3
            $0.long = true
        }
        XCTAssertEqual(tightens.mark, "5›3")
        XCTAssertEqual(tightens.line(.numeric), "Left 5 tightens 3 long")
        XCTAssertEqual(tightens.rest, "long")
        XCTAssertEqual(tightens.with { $0.remark = "don’t cut" }.rest, "long, don’t cut")
        XCTAssertEqual(tightens.with { $0.change?.kind = .opens }.rest, "opens 3 long")
        let hairpin = Corner.example(grade: 1).with { $0.remark = "crest" }
        XCTAssertEqual(hairpin.mark, "Hairpin")
        XCTAssertEqual(hairpin.numberMark, "1")
        XCTAssertEqual(hairpin.rest, "crest")
        XCTAssertEqual(Corner.example(grade: 4).rest, "")
    }
}

private extension Corner {
    func with(_ change: (inout Corner) -> Void) -> Corner {
        var corner = self
        change(&corner)
        return corner
    }
}
