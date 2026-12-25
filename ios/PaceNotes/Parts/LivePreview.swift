#if DEBUG
import PaceNotesCore
import SwiftUI

/// The live display in each of its sizes, to look at without a car or a locked phone: `-show live`.
struct LivePreview: View {
    @Environment(AppModel.self) private var model
    @State private var samples: [LiveDrive.ContentState] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(samples.indices, id: \.self) { i in row(samples[i], isStale: false) }
                if let last = samples.last { row(last, isStale: true) }
            }
            .padding(12)
        }
        .background(.gray)
        .onAppear { samples = model.liveSamples() }
    }

    private func row(_ state: LiveDrive.ContentState, isStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LiveBoard(state: state, isStale: isStale).frame(width: 360).background(Color.coal, in: .rect(cornerRadius: 24))
            HStack(spacing: 6) {
                // About the sizes in a car.
                ForEach([CGSize(width: 170, height: 78), CGSize(width: 240, height: 78)], id: \.width) { size in
                    LiveGlance(state: state, isStale: isStale)
                        .frame(width: size.width, height: size.height)
                        .background(Color.coal, in: .rect(cornerRadius: 16))
                }
            }
            HStack {
                LiveMark(state: state, isStale: isStale)
                Spacer()
                LiveDistance(state: state, isStale: isStale)
                LiveMark(state: state, isStale: isStale, hasText: false).padding(.leading, 40)
            }
            .foregroundStyle(.white).padding(.horizontal, 12).frame(width: 300, height: 37).background(.black, in: .capsule)
        }
    }
}
#endif
