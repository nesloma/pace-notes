import XCTest
@testable import PaceNotesCore

final class PlannerTests: XCTestCase {
    private func ring(_ radius: Double) -> Route {
        let centre = Point(longitude: -121.06, latitude: 39.22)
        let path = Path(stride(from: 0.0, through: 350, by: 10).map { travel(centre, $0, radius) })!
        return Route(name: "Ring", kind: .loop, path: path, corners: findCorners(path))
    }

    func testAnyLengthInTheRangeIsAsGoodAndALittleOutsideWillDo() {
        let length = ring(1000).path.length
        XCTAssertEqual(rankLoops([ring(1300), ring(900)], lengths: length * 0.8...length * 1.4), [0, 1])
        XCTAssertEqual(rankLoops([ring(1150), ring(1000)], lengths: length * 0.5...length * 1.01), [1, 0])
        XCTAssertEqual(rankLoops([ring(1300), ring(500)], lengths: length * 0.8...length), [])
    }
}
