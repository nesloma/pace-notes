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

/// A note's sign in a list: the corner on its colour, or a crest's mark. A crest has no grade, so no colour.
struct NoteSign: View {
    let note: any Note
    let size: CGFloat

    var body: some View {
        Group {
            if let corner = note as? Corner {
                CornerSign(corner).foregroundStyle(Color.coal).background(corner.color, ignoresSafeAreaEdges: [])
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
