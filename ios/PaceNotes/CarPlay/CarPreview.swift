#if DEBUG
import CarPlay
import SwiftUI

/// The car's screen drawn on the phone, to look at without a car: `-show car-1200`. The map is the real one. The cards
/// are only sketched, from what CarPlay has been given.
struct CarPreview: View {
    @Environment(AppModel.self) private var model
    @State private var guide: CarGuide?

    var body: some View {
        // The size of a common car screen, and what Apple's own things cover of it.
        let size = CGSize(width: 800, height: 480)
        let insets = UIEdgeInsets(top: 0, left: 330, bottom: 0, right: 70)
        GeometryReader { space in
            ZStack(alignment: .topLeading) {
                Host(insets: insets)
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in cards.padding(12) }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .scaleEffect(min(space.size.width / size.width, space.size.height / size.height), anchor: .topLeading)
        }
        .background(.gray)
        .onAppear { guide = CarGuide(model, nil) }
    }

    @ViewBuilder
    private var cards: some View {
        if let guide {
            VStack(alignment: .leading, spacing: 4) {
                Text((guide.map.leadingNavigationBarButtons + guide.map.trailingNavigationBarButtons)
                    .compactMap(\.title).map { "[\($0)]" }.joined(separator: " "))
                ForEach(guide.session?.upcomingManeuvers ?? [], id: \.self) { card in
                    HStack {
                        if let image = card.symbolImage { Image(uiImage: image) }
                        VStack(alignment: .leading) {
                            if let first = card.initialTravelEstimates { Text("\(first.distanceRemaining.formatted())") }
                            Text(card.instructionVariants.first ?? "").font(.title3.bold())
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .background(Color(uiColor: card.cardBackgroundColor ?? .darkGray))
                }
                Text(guide.lastShown)
            }
            .frame(width: 300)
            .padding(4)
            .background(.white)
            .foregroundStyle(.black)
        }
    }

    private struct Host: UIViewControllerRepresentable {
        let insets: UIEdgeInsets

        func makeUIViewController(context: Context) -> UIViewController {
            let host = UIHostingController(rootView: CarMap().environment(AppModel.shared))
            host.additionalSafeAreaInsets = insets
            return host
        }

        func updateUIViewController(_ host: UIViewController, context: Context) {}
    }
}
#endif
