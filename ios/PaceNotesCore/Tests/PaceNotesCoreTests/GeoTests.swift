import XCTest
@testable import PaceNotesCore

final class GeoTests: XCTestCase {
    func testTravelThenMeasure() {
        let start = Point(longitude: -121.06, latitude: 39.22)
        for compass in stride(from: 0.0, to: 360, by: 30) {
            let end = travel(start, compass, 500)
            XCTAssertEqual(distance(start, end), 500, accuracy: 0.01)
            XCTAssertEqual(turnBetween(compass, heading(start, end)), 0, accuracy: 0.01)
        }
    }

    func testTurnsWrapAroundNorth() {
        XCTAssertEqual(turnBetween(350, 10), 20)
        XCTAssertEqual(turnBetween(10, 350), -20)
    }
}
