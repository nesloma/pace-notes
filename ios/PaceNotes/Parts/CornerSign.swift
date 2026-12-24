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

/// A note's sign in a list: the corner on its colour, a turn, or a crest's mark. A crest has no grade, so no colour.
struct NoteSign: View {
    let note: any Note
    /// The route's, for the shape of a roundabout.
    let path: PaceNotesCore.Path
    let size: CGFloat

    var body: some View {
        Group {
            if let look = SignLook(note, on: path) {
                SignTile(look: look)
            } else {
                CrestMark().padding(size / 10).accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
        .opacity(note.muted ? 0.35 : 1)
    }
}

/// The six grades. Touch one to hear it called.
struct GradeScale: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(1...6, id: \.self) { grade in
                    let corner = Corner.example(grade: grade)
                    Button { model.hear([corner]) } label: {
                        VStack(spacing: 0) {
                            CornerSign(corner).aspectRatio(1, contentMode: .fit).frame(maxWidth: 52)
                            Text("\(grade)").font(.system(size: 24, weight: .heavy))
                        }
                        .padding(.top, 6)
                        .padding(.bottom, 8)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Color.coal)
                        .background(Color.grade(grade), in: .rect(cornerRadius: 6))
                    }
                    .buttonStyle(.pressed)
                    .accessibilityLabel("Grade \(grade), “\(corner.line(model.preferences.wording))”")
                    .accessibilityHint("Says it")
                }
            }
            HStack {
                Text("Tightest")
                Spacer()
                Label("Touch to hear", systemImage: "speaker.wave.2.fill")
                Spacer()
                Text("Gentlest")
            }
            .font(.footnote)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(Color.soft)
            .accessibilityHidden(true)
        }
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
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(Color.soft)
    }
}
