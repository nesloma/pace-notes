import PaceNotesCore
import SwiftUI

/// The arrow of a corner or a turn, in one colour. Give it a square frame.
struct CornerSign: View {
    let sign: Sign

    init(_ corner: Corner) { sign = Sign(corner) }
    init(_ sign: Sign) { self.sign = sign }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            context.scaleBy(x: scale, y: scale)
            let ink = GraphicsContext.Shading.foreground
            var faint = context
            faint.opacity = 0.35
            for road in sign.others {
                faint.stroke(
                    SwiftUI.Path { $0.addLines(road.map(\.point)) }, with: ink,
                    style: StrokeStyle(lineWidth: Sign.roadWidth))
            }
            context.stroke(
                SwiftUI.Path { $0.addLines(sign.road.map(\.point)) }, with: ink,
                style: StrokeStyle(lineWidth: Sign.roadWidth, lineJoin: .round))
            let r = Sign.ballRadius
            context.fill(
                SwiftUI.Path(ellipseIn: CGRect(x: sign.ball.x - r, y: sign.ball.y - r, width: 2 * r, height: 2 * r)),
                with: ink)
            context.fill(
                SwiftUI.Path {
                    $0.addLines(sign.arrow.map(\.point))
                    $0.closeSubpath()
                }, with: ink)
        }
        .accessibilityHidden(true)
    }
}

private extension Sign.Spot {
    var point: CGPoint { CGPoint(x: x, y: y) }
}

/// A corner's or a turn's sign in its colours. The finish is a flag. Give it a square frame.
struct SignTile: View {
    let look: SignLook
    var isNight = false

    var body: some View {
        Group {
            if look.isFinish {
                GeometryReader { box in
                    Image(systemName: "flag.checkered")
                        .resizable().scaledToFit().fontWeight(.bold)
                        .padding(0.2 * box.size.width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityHidden(true)
            } else {
                CornerSign(look.sign)
            }
        }
        .foregroundStyle(isNight ? look.nightInk : look.ink)
        .background(isNight ? Color.coal : look.color, ignoresSafeAreaEdges: [])
    }
}

/// How a corner or a turn is signed.
struct SignLook {
    let sign: Sign
    let color: Color
    /// On that colour, and on the dark at night, where a whole bright tile would dazzle.
    let ink, nightInk: Color
    let isFinish: Bool

    /// Without a grade it is a turn.
    init(_ sign: Sign, grade: Int?, isFinish: Bool = false) {
        (self.sign, self.isFinish) = (sign, isFinish)
        color = grade.map(Color.grade) ?? .guide
        ink = grade == nil ? .white : .coal
        nightInk = grade.map(Color.grade) ?? .guideNight
    }

    init(_ corner: Corner) { self.init(Sign(corner), grade: corner.tightGrade) }

    init(_ turn: Turn, on path: PaceNotesCore.Path) {
        self.init(Sign(turn, on: path), grade: nil, isFinish: turn.way == .finish)
    }

    /// Nil for a crest, which has a mark of its own.
    init?(_ note: any Note, on path: PaceNotesCore.Path) {
        if let corner = note as? Corner { self.init(corner) } else if let turn = note as? Turn {
            self.init(turn, on: path)
        } else { return nil }
    }
}
