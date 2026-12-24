import PaceNotesCore
import SwiftUI

/// The road from the side, from start to finish: how it rises and falls, its crests, and under it the corners
/// in their colours. Until the heights are known it says how far the search for them is.
struct RoadProfile: View {
    /// With corrections.
    let route: Route
    /// Metres, every 10 m along the road, nil where not known.
    let heights: [Double?]
    let search: AppModel.CrestSearch

    private static let strip: CGFloat = 12
    private static let least = 60.0 // metres of height the picture always spans, so that a flat road looks flat

    var body: some View {
        Canvas { context, size in
            let ground = size.height - Self.strip
            let across = { (s: Double) -> Double in s / route.path.length * size.width }
            draw(context, ground: ground, across)
            context.fill(Path(CGRect(x: 0, y: ground, width: size.width, height: Self.strip)), with: .color(.fill))
            // On a long route corners share a place. The tighter is drawn over the gentler.
            for corner in route.corners.filter({ !$0.muted }).sorted(by: { $0.tightGrade > $1.tightGrade }) {
                let (from, to) = (across(corner.entry), across(corner.exit))
                context.fill(
                    Path(CGRect(x: from, y: ground, width: max(3, to - from), height: Self.strip)),
                    with: .color(corner.color))
            }
        }
        .overlay {
            if let text = search.text {
                Text(text).font(.subheadline).foregroundStyle(Color.soft).padding(.bottom, Self.strip)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(search.text ?? "The road from the side, with \(counted(route.crests.count, "crest"))")
    }

    private func draw(_ context: GraphicsContext, ground: Double, _ across: (Double) -> Double) {
        let known = heights.indices.compactMap { i in heights[i].map { (s: Double(i) * 10, z: $0) } }
        guard let first = known.first, let last = known.last,
              let low = known.map(\.z).min(), let high = known.map(\.z).max() else { return }
        // Room below so that the lowest road is off the ground, and above for a crest's mark.
        let scale = (ground - 28) / max(Self.least, high - low)
        let up = { (z: Double) in ground - 6 - (z - low) * scale }
        let line = known.map { CGPoint(x: across($0.s), y: up($0.z)) }
        let hill = [CGPoint(x: across(first.s), y: ground)] + line + [CGPoint(x: across(last.s), y: ground)]
        context.fill(Path { $0.addLines(hill) }, with: .color(.fill))
        context.stroke(
            Path { $0.addLines(line) }, with: .color(.ink), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        var free = 0.0 // where the next mark has room
        for crest in route.crests where !crest.muted && across(crest.entry) - 11 >= free {
            guard let z = heights[min(heights.count - 1, Int(crest.entry / 10))] else { continue }
            let mark = CGRect(x: across(crest.entry) - 11, y: up(z) - 20, width: 22, height: 14)
            context.fill(CrestMark().path(in: mark), with: .color(.ink))
            free = mark.maxX
        }
    }

    private typealias Path = SwiftUI.Path
}

extension AppModel.CrestSearch {
    /// Nil when there is nothing to explain.
    var text: String? {
        switch self {
        case .off, .found: nil
        case .looking: "Looking for crests"
        case .waiting: "Crests: waiting for a connection"
        case .unknown: "Crests: no heights for this road"
        }
    }
}
