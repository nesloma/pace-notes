import PaceNotesCore
import SwiftUI

/// A corner's arrow, in one colour. Give it a square frame.
struct CornerSign: View {
    let sign: Sign

    init(_ corner: Corner) { sign = Sign(corner) }
    init(_ sign: Sign) { self.sign = sign }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            context.scaleBy(x: scale, y: scale)
            let ink = GraphicsContext.Shading.foreground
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

/// The six grades explained.
struct GradeScale: View {
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(1...6, id: \.self) { grade in
                    VStack(spacing: 0) {
                        CornerSign(.example(grade: grade)).frame(width: 52, height: 52)
                        Text("\(grade)").font(.system(size: 24, weight: .heavy))
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Color.black)
                    .background(Color.grade(grade), in: .rect(cornerRadius: 6))
                }
            }
            GradeEnds()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Corners are graded 1 to 6. 1 is the tightest, 6 the gentlest.")
    }
}

struct GradeEnds: View {
    var body: some View {
        HStack {
            Text("Tightest")
            Spacer()
            Text("Gentlest")
        }
        .font(.footnote)
        .foregroundStyle(Color.soft)
    }
}
