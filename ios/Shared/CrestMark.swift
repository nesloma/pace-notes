import SwiftUI

/// The sign for a crest: the road from the side, going over a hump. Always beside its word, or on the map.
struct CrestMark: SwiftUI.Shape {
    func path(in box: CGRect) -> SwiftUI.Path {
        let size = min(box.width, box.height * 1.6)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: box.midX + (x - 0.5) * size, y: box.midY + (y - 0.5) * size / 1.6)
        }
        var road = SwiftUI.Path()
        road.move(to: at(0.06, 0.84))
        road.addCurve(to: at(0.5, 0.16), control1: at(0.28, 0.84), control2: at(0.3, 0.16))
        road.addCurve(to: at(0.94, 0.84), control1: at(0.7, 0.16), control2: at(0.72, 0.84))
        return road.strokedPath(StrokeStyle(lineWidth: size * 0.12, lineCap: .round, lineJoin: .round))
    }
}
