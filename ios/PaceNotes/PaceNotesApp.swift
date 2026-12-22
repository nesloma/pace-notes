import SwiftUI

@main
struct PaceNotesApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(.ink)
                #if DEBUG
                .onAppear {
                    if let screen = UserDefaults.standard.string(forKey: "show") { model.show(screen) }
                }
                #endif
        }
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
                        }
                    }
            }
        }
    }
}
