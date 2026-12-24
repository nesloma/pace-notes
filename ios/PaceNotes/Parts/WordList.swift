import PaceNotesCore
import SwiftUI

/// What the words in a note mean. Touch one to hear it.
struct WordList: View {
    /// Two columns, side by side.
    var isWide = false

    @Environment(AppModel.self) private var model

    private static let examples: [(corners: [Corner], meaning: String)] = [
        ([.left(4, long: true)], "It goes on for a while."),
        ([.left(5, .init(kind: .tightens, grade: 3))], "It gets tighter before it ends."),
        ([.left(2, .init(kind: .opens, grade: 4))], "It opens out before it ends."),
        ([.left(4, crest: 0)], "It goes over the top of a rise."),
        ([.left(3), .example(grade: 4)], "The next corner follows at once."),
        ([.left(4), .example(grade: 2).at(150)], "150 metres, then the next corner."),
    ]

    var body: some View {
        if isWide {
            HStack(alignment: .top, spacing: 32) {
                list(Self.examples.prefix(3))
                list(Self.examples.dropFirst(3))
            }
        } else {
            list(Self.examples[...])
        }
    }

    private func list(_ examples: ArraySlice<(corners: [Corner], meaning: String)>) -> some View {
        VStack(spacing: 0) {
            ForEach(examples, id: \.meaning) { corners, meaning in
                let phrase = phraseFor(corners, model.preferences.wording)
                Button { model.hear(corners) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(phrase.prefix(1).uppercased() + phrase.dropFirst()).font(.body.weight(.semibold))
                            Text(meaning).font(.subheadline).foregroundStyle(Color.soft)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.soft).accessibilityHidden(true)
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: 52)
                }
                .buttonStyle(.pressed)
                .accessibilityHint("Says it")
                if meaning != examples.last?.meaning { Rule() }
            }
        }
    }
}

private extension Corner {
    static func left(_ grade: Int, long: Bool = false, crest: Double? = nil, _ change: Change? = nil) -> Corner {
        var corner = example(grade: grade)
        (corner.dir, corner.long, corner.crest, corner.change) = (.left, long, crest, change)
        return corner
    }

    /// The same corner, further along the road.
    func at(_ metres: Double) -> Corner {
        var corner = self
        (corner.entry, corner.exit) = (exit + metres, exit + metres)
        return corner
    }
}
