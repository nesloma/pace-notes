import PaceNotesCore
import SwiftUI

struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var search = PlaceSearch()
    @State private var text = ""
    @State private var isSearching = false
    @State private var showsSettings = false

    var body: some View {
        GeometryReader { space in
            ScrollView {
                let layout = height == .compact
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(spacing: 28))
                layout {
                    loop
                    if height != .compact { Spacer(minLength: 0) }
                    grades
                }
                .padding(16)
                .frame(minHeight: height == .compact ? nil : space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .overlay { if isSearching { matches } }
        .background(Color.ground)
        .navigationTitle("Where to?")
        .searchable(
            text: $text, isPresented: $isSearching,
            placement: .navigationBarDrawer(displayMode: .always), prompt: "Place or address")
        .onChange(of: text) { search.update(text) }
        .onSubmit(of: .search) { model.go(to: text) }
        .toolbar {
            Button("Settings", systemImage: "slider.horizontal.3") { showsSettings = true }
        }
        .sheet(isPresented: $showsSettings) { SettingsSheet() }
        .sheet(isPresented: Binding(get: { model.planning != nil }, set: { if !$0 { model.cancelPlanning() } })) {
            PlanningSheet()
        }
    }

    private var loop: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            Text("Or a winding loop from here").font(.title2.bold())
            let picker = Picker("Loop length", selection: $model.preferences.loop) {
                ForEach(LoopSize.allCases, id: \.self) { Text($0.name) }
            }
            if typeSize.isAccessibilitySize { picker.pickerStyle(.menu) } else { picker.pickerStyle(.segmented) }
            let miles = model.preferences.loop.miles
            Text("\(miles.lowerBound) to \(miles.upperBound) miles").font(.subheadline).foregroundStyle(Color.soft)
            Button("Find a loop") { model.findLoop() }.buttonStyle(.main)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var grades: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How corners are called").font(.title2.bold())
            GradeScale()
            Button("Try it on a demo road") { model.startDemo() }.buttonStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var matches: some View {
        List(search.matches, id: \.self) { match in
            Button { model.go(to: match) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(match.title).font(.body.weight(.semibold))
                    if !match.subtitle.isEmpty {
                        Text(match.subtitle).font(.subheadline).foregroundStyle(Color.soft)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .listRowBackground(Color.ground)
        }
        .listStyle(.plain)
        .overlay {
            if search.foundNothing {
                ContentUnavailableView(
                    "No places found", systemImage: "magnifyingglass", description: Text("Try adding a town."))
            }
        }
        .background(Color.ground)
    }
}

/// Waiting for a plan, or what went wrong.
private struct PlanningSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    // The last thing shown, so that the sheet is not blank while it slides away.
    @State private var planning = AppModel.Planning.loop
    @State private var isSlow = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                switch planning {
                case .destination(let place):
                    waiting("Finding the way", "Comparing routes to \(place).")
                case .loop:
                    waiting(
                        "Looking for a winding loop",
                        "Comparing roads in four directions. This can take a few seconds.")
                case .failed(let issue):
                    failed(issue)
                }
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents(typeSize.isAccessibilitySize ? [.medium, .large] : [.height(340)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.card)
        .onChange(of: model.planning, initial: true) {
            if let now = model.planning { planning = now }
        }
        .task(id: planning) {
            isSlow = false
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { isSlow = true }
        }
        .onChange(of: title, initial: true) { AccessibilityNotification.Announcement(title).post() }
    }

    private var title: String {
        switch planning {
        case .destination: "Finding the way"
        case .loop: "Looking for a winding loop"
        case .failed(let issue): issue.title
        }
    }

    @ViewBuilder
    private func waiting(_ title: String, _ text: String) -> some View {
        ProgressView().controlSize(.large).frame(height: 56)
        words(title, isSlow ? "Still looking. Maps is taking longer than usual." : text)
        Button("Cancel") { model.cancelPlanning() }.buttonStyle(.secondary)
    }

    @ViewBuilder
    private func failed(_ issue: PlanIssue) -> some View {
        Image(systemName: issue.symbol).font(.system(size: 44)).frame(height: 56).accessibilityHidden(true)
        words(issue.title, issue.text)
        switch issue.remedy {
        case .none: EmptyView()
        case .retry: Button("Try again") { model.tryAgain() }.buttonStyle(.main)
        case .settings:
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.main)
        }
        Button("Close") { model.cancelPlanning() }.buttonStyle(.quiet)
    }

    @ViewBuilder
    private func words(_ title: String, _ text: String) -> some View {
        Text(title).font(.title2.bold())
        Text(text).foregroundStyle(Color.soft).padding(.bottom, 8)
    }
}

struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Picker("Wording", selection: $model.preferences.wording) {
                        Text("“Left 3”").tag(Wording.numeric)
                        Text("“Left medium”").tag(Wording.descriptive)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Wording")
                } footer: {
                    Text("1 is the tightest corner, 6 the gentlest.")
                }
                Section {
                    Toggle("Speak the notes", isOn: $model.preferences.sound)
                    Toggle("Prefer winding routes", isOn: $model.preferences.prefersWinding)
                } footer: {
                    Text("Picks the route with more bends when there is a choice.")
                }
                .tint(.green)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
