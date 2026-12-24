import XCTest
@testable import PaceNotesCore

/// What spec/vectors.json does not have: notes that are off, a voice of known speed, a car placed too far on, no heights.
final class DriveTests: XCTestCase {
    private let path = Path(demoPoints())!

    private func calls(_ route: Route, seconds: @escaping (String) -> Double = speechSeconds) -> [(time: Double, say: Call)] {
        let drive = Drive(route, seconds: seconds)
        var car = SimCar(route)
        var calls: [(time: Double, say: Call)] = []
        var quietAt = 0.0
        while let fix = car.step(0.1) {
            let isWhole = abs(fix.time - fix.time.rounded()) < 0.01
            let view = drive.step(time: fix.time, fix: isWhole ? fix : nil, busy: fix.time < quietAt)
            XCTAssertFalse(view.next.contains { $0.corner.muted })
            guard let say = view.say else { continue }
            calls.append((fix.time, say))
            quietAt = fix.time + seconds(say.text)
        }
        return calls
    }

    func testNotesThatAreOffAreNeitherSaidNorShown() {
        var route = Route(name: "", kind: .demo, path: path, corners: findCorners(path))
        let crest = Crest(id: "crest1", entry: 800, at: path.place(at: 800).point, heading: 0)
        route.crests = [crest]
        XCTAssertTrue(calls(route).contains { $0.say.text.contains("crest") })
        let muted = route.corners[2]
        route.corners = applyReviews(route.corners, [Review(muted, Changes(muted: true))])
        route.crests = reviewCrests([crest], [Review(crest, Changes(muted: true))])
        let said = calls(route)
        XCTAssertFalse(said.contains { $0.say.text.contains("crest") })
        XCTAssertEqual(Set(said.flatMap { $0.say.corners.map(\.id) }), Set(route.corners.map(\.id)).subtracting([muted.id]))
    }

    func testReviewsOfACrestAndACornerAtOnePlaceStayApart() {
        let corner = findCorners(path)[2]
        let crest = Crest(id: "crest1", entry: corner.apex, at: corner.at, heading: corner.heading)
        let ofCorner = Review(corner, Changes(remark: "gravel"))
        let ofCrest = Review(crest, Changes(muted: true))
        let both = putReview([ofCorner], ofCrest)
        XCTAssertEqual(both, [ofCorner, ofCrest])
        XCTAssertFalse(applyReviews([corner], both)[0].muted)
        XCTAssertTrue(reviewCrests([crest], both)[0].muted)
        XCTAssertEqual(removeReview(both, crest), [ofCorner])
        XCTAssertEqual(removeReview(both, corner), [ofCrest])
    }

    func testASlowerVoiceStartsSooner() {
        let route = Route(name: "", kind: .demo, path: path, corners: findCorners(path))
        let usual = calls(route)[0]
        let slow = calls(route) { speechSeconds($0) + 2 }[0]
        XCTAssertEqual(slow.say.text, usual.say.text)
        XCTAssertEqual(slow.time, usual.time - 2, accuracy: 0.5)
    }

    func testACornerThoughtToBeBehindTheCarIsCalledAfterAll() {
        let corner = findCorners(path)[2]
        var caller = Caller([corner], .numeric)
        XCTAssertNil(caller.step(s: corner.entry + 5, speed: 15, time: 0, busy: false))
        XCTAssertEqual(caller.status(corner.id), .missed)
        XCTAssertNotNil(caller.step(s: corner.entry - 40, speed: 15, time: 1, busy: false))
    }

    func testUnknownHeightsGiveNoCrests() {
        XCTAssertTrue(findCrests(path, []).isEmpty)
        XCTAssertTrue(findCrests(path, heightPoints(path).map { _ in nil }).isEmpty)
        let crest = Crest(id: "crest1", entry: 800, at: path.place(at: 800).point, heading: 0)
        XCTAssertTrue(confirmCrests([crest], []).isEmpty)
    }
}
