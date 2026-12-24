import CryptoKit
import Foundation
import PaceNotesCore

/// Heights of the bare ground along a road, from the US Geological Survey (3DEP): free, without a key,
/// and for the United States only. Asking tells the survey where the road goes. So it is asked about the
/// chosen route alone, and never about the ends of it, which are often somebody's home.
///
/// Every answer is kept. The same road is asked about only once, and a search that was interrupted goes on
/// from where it stopped. Without a connection, a request waits for one.
struct Heights {
    typealias Load = (URLRequest, _ onWait: @escaping @Sendable () -> Void) async throws -> Data

    private static let ends = 30 // heights, 10 m apart, at both ends of a route that are never asked for
    private static let batch = 500 // places in one request

    var load: Load = Heights.askSurvey
    /// Called with true when there is no connection to go on with, and false when there is again.
    var onWaiting: @Sendable (Bool) -> Void = { _ in }

    /// Metres at the engine's `heightPoints`, nil where not known, and the crests they show.
    func survey(_ path: PaceNotesCore.Path) async throws -> (heights: [Double?], crests: [Crest]) {
        let points = heightPoints(path)
        guard points.count > 2 * Self.ends, isCovered(points[0]) else { return ([], []) }
        let end = [Double?](repeating: nil, count: Self.ends)
        let heights = end + (try await at(points.dropFirst(Self.ends).dropLast(Self.ends))) + end
        // Most of the road has no crest. Only where there may be one is it worth a second look.
        let found = findCrests(path, heights)
        return (heights, confirmCrests(found, try await at(pointsBeside(path, found)[...])))
    }

    /// Roughly the United States, so that no road elsewhere is sent for nothing.
    private func isCovered(_ point: Point) -> Bool {
        (17...72).contains(point.latitude) && (-180...(-64)).contains(point.longitude)
    }

    private func at(_ points: ArraySlice<Point>) async throws -> [Double?] {
        var heights: [Double?] = []
        for start in stride(from: points.startIndex, to: points.endIndex, by: Self.batch) {
            heights += try await answer(for: points[start..<min(start + Self.batch, points.endIndex)])
        }
        return heights
    }

    private func answer(for points: ArraySlice<Point>) async throws -> [Double?] {
        // A tenth of a metre is plenty, and keeps the same road the same.
        let places = points.map { String(format: "[%.6f,%.6f]", $0.longitude, $0.latitude) }.joined(separator: ",")
        let file = try Self.folder().appendingPathComponent(
            SHA256.hash(data: Data(places.utf8)).map { String(format: "%02x", $0) }.joined())
        if let kept = try? JSONDecoder().decode([Double?].self, from: Data(contentsOf: file)) { return kept }
        let heights = try await askPatiently(for: places, count: points.count)
        try? JSONEncoder().encode(heights).write(to: file, options: .atomic)
        return heights
    }

    /// The survey is often busy (502) for a moment.
    private func askPatiently(for places: String, count: Int) async throws -> [Double?] {
        for wait in [2.0, 5, 15] {
            do { return try await ask(for: places, count: count) } catch {
                try await Task.sleep(for: .seconds(wait)) // throws if nobody wants the answer any more
            }
        }
        return try await ask(for: places, count: count)
    }

    private func ask(for places: String, count: Int) async throws -> [Double?] {
        struct Answer: Decodable {
            struct Sample: Decodable { var locationId: Int; var value: String }
            var samples: [Sample]
        }
        var request = URLRequest(url: URL(string:
            "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/getSamples")!)
        var form = URLComponents()
        form.queryItems = [
            .init(name: "geometry", value: "{\"points\":[\(places)],\"spatialReference\":{\"wkid\":4326}}"),
            .init(name: "geometryType", value: "esriGeometryMultipoint"),
            .init(name: "interpolation", value: "RSP_BilinearInterpolation"),
            .init(name: "returnFirstValueOnly", value: "true"),
            .init(name: "f", value: "json"),
        ]
        request.httpMethod = "POST"
        request.httpBody = form.percentEncodedQuery.map { Data($0.utf8) }
        let onWaiting = onWaiting
        let data = try await load(request) { onWaiting(true) }
        onWaiting(false)
        var heights = [Double?](repeating: nil, count: count)
        // Ground that was not surveyed comes back as the word NoData.
        for sample in try JSONDecoder().decode(Answer.self, from: data).samples
        where heights.indices.contains(sample.locationId) {
            heights[sample.locationId] = Double(sample.value)
        }
        return heights
    }

    // MARK: The connection

    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.waitsForConnectivity = true
        settings.timeoutIntervalForRequest = 30
        return URLSession(configuration: settings)
    }()

    private final class Watcher: NSObject, URLSessionTaskDelegate {
        let onWait: @Sendable () -> Void
        init(_ onWait: @escaping @Sendable () -> Void) { self.onWait = onWait }
        func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) { onWait() }
    }

    static let askSurvey: Load = { request, onWait in
        let (data, response) = try await session.data(for: request, delegate: Watcher(onWait))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// The system empties this folder when the phone runs out of space.
    private static func folder() throws -> URL {
        let folder = try FileManager.default.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("heights")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
