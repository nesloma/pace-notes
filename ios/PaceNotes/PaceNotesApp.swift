import SwiftUI

@main
struct PaceNotesApp: App {
    private let model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            screen
                .environment(model)
                .tint(.ink)
                .measuringRoom()
                #if DEBUG
                .actingAs(UserDefaults.standard.string(forKey: "as"))
                .onAppear {
                    if let screen = UserDefaults.standard.string(forKey: "show") { model.show(screen) }
                }
                #endif
        }
    }

    @ViewBuilder
    private var screen: some View {
        #if DEBUG
        if model.previewsCar { CarPreview() } else if model.previewsLive { LivePreview() } else { RootView() }
        #else
        RootView()
        #endif
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if let route = model.driving {
            DriveScreen(route: route)
        } else if let summary = model.summary {
            FinishScreen(summary: summary)
        } else {
            NavigationStack(path: $model.path) {
                HomeScreen()
                    .navigationDestination(for: AppModel.Screen.self) { screen in
                        switch screen {
                        case .route: RouteScreen()
                        case .notes: NotesScreen()
                        case .settings: SettingsScreen()
                        }
                    }
            }
        }
    }
}

#if DEBUG
private extension View {
    /// Draws the app at another phone's size, for screenshots on the one simulator: `-as 390x844`.
    @ViewBuilder
    func actingAs(_ size: String?) -> some View {
        if let size, case let sides = size.split(separator: "x").compactMap({ Double($0) }), sides.count == 2 {
            let isWide = sides[0] > sides[1]
            GeometryReader { space in
                // An ordinary iPhone has as much at both sides, and no bar at one of them.
                safeAreaPadding(isWide
                    ? EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59)
                    : EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0))
                    .frame(width: sides[0], height: sides[1])
                    .environment(\.verticalSizeClass, sides[1] < 500 ? .compact : .regular)
                    .environment(\.horizontalSizeClass, .compact)
                    .scaleEffect(min(1, space.size.width / sides[0], space.size.height / sides[1]))
                    .frame(width: space.size.width, height: space.size.height)
            }
            .padding(2) // away from the real phone's insets, which would add to these
            .background(.gray)
        } else {
            self
        }
    }
}
#endif
