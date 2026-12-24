import Foundation
import PaceNotesCore

/// Everything needed to replay a drive through the engine: the route, the raw
/// fixes, and what was said.
struct Recording: Encodable {
    struct Said: Encodable { var time, s: Double; var text: String }
    struct Road: Encodable {
        var name: String
        var kind: Route.Kind
        var duration: Double?
        var points: [Point]
        var corners: [Corner]
        var crests: [Crest]
        var turns: [Turn]

        init(_ route: Route) {
            (name, kind, duration, points) = (route.name, route.kind, route.duration, route.path.points)
            (corners, crests, turns) = (route.corners, route.crests, route.turns)
        }
    }
    /// The route changed on the way.
    struct Reroute: Encodable { var time: Double; var route: Road }

    private static let maxFixes = 40_000 // about 11 hours at one per second

    let format = "pace-notes-drive"
    let version = 1
    let savedAt = Date()
    let wording: Wording
    let route: Road
    private(set) var reroutes: [Reroute] = []
    private(set) var fixes: [Fix] = []
    private(set) var calls: [Said] = []

    init(_ route: Route, _ wording: Wording) {
        self.wording = wording
        self.route = Road(route)
    }

    mutating func changed(to route: Route, time: Double) { reroutes.append(Reroute(time: time, route: Road(route))) }

    mutating func add(_ fix: Fix) {
        if fixes.count < Self.maxFixes { fixes.append(fix) }
    }

    mutating func said(_ text: String, time: Double, s: Double) {
        calls.append(Said(time: time, s: s.rounded(), text: text))
    }

    /// Writes a file ready to share.
    func file() throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let day = savedAt.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
            timeZone: .current, calendar: .current))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("drive-\(day).json")
        try encoder.encode(self).write(to: url)
        return url
    }
}
