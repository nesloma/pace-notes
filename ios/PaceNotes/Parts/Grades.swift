import PaceNotesCore
import SwiftUI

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
