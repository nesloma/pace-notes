import CarPlay
import PaceNotesCore
import SwiftUI

/// The car's screen, while the phone is connected to one. iOS makes it: see the scene manifest in Info.plist.
final class CarPlayScene: UIResponder, CPTemplateApplicationSceneDelegate {
    private var guide: CarGuide?

    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene, didConnect interface: CPInterfaceController, to window: CPWindow
    ) {
        window.rootViewController = UIHostingController(rootView: CarMap().environment(AppModel.shared))
        guide = CarGuide(AppModel.shared, interface)
    }

    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene, didDisconnect interface: CPInterfaceController, from window: CPWindow
    ) {
        guide?.close()
        guide = nil
        window.rootViewController = nil
    }
}

/// The map under everything on the car's screen. Apple allows nothing else on it.
struct CarMap: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let route = model.driving {
                DriveMap(route: route, isNight: colorScheme == .dark)
            } else if let route = model.chosen {
                RouteMap(route: route)
            } else {
                HereMap()
            }
        }
        .ignoresSafeArea()
    }
}

/// Where the car is, before there is a route.
private struct HereMap: UIViewRepresentable {
    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.showsCompass = false
        map.showsUserLocation = true
        map.userTrackingMode = .follow
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {}
}
