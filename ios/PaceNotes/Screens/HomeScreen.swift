import PaceNotesCore
import SwiftUI

struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.room) private var room
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var search = PlaceSearch()
    @State private var text = ""
    @FocusState private var isTyping: Bool
    @State private var showsWords = false

    private var isSearching: Bool { !text.isEmpty }

    var body: some View {
        Group {
            if room.isWide {
                Halves {
                    VStack(spacing: 0) {
                        field
                        if isSearching { matches } else {
                            scrolling {
                                loop
                                Spacer(minLength: 0)
                                demo
                            }
                        }
                    }
                } second: {
                    scrolling {
                        grades
                        WordList()
                    }
                }
            } else {
                VStack(spacing: 0) {
                    field
                    if isSearching { matches } else {
                        scrolling {
                            loop
                            Spacer(minLength: 0)
                            grades
                            if room.isBig {
                                WordList(isWide: !typeSize.isAccessibilitySize)
                                demo
                            } else {
                                ButtonPair {
                                    Button("All the words") { showsWords = true }.buttonStyle(.secondary)
                                    demo
                                }
                                .padding(.top, -16)
                            }
                        }
                    }
                }
            }
        }
        .background(Color.ground)
        .navigationTitle("Where to?")
        .toolbar {
            Button("Settings", systemImage: "slider.horizontal.3") { model.path.append(.settings) }
        }
        .sheet(isPresented: $showsWords) { words }
        .sheet(isPresented: Binding(get: { model.planning != nil }, set: { if !$0 { model.cancelPlanning() } })) {
            PlanningSheet()
        }
        #if DEBUG
        .onAppear { showsWords = model.showsWords }
        #endif
    }

    /// Fills the height, so that a Spacer can push the last things down to the thumb.
    private func scrolling(@ViewBuilder _ content: () -> some View) -> some View {
        let content = VStack(alignment: .leading, spacing: 28, content: content)
        return GeometryReader { space in
            ScrollView {
                content.padding(16).frame(minHeight: space.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    // MARK: A place

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.soft).accessibilityHidden(true)
            TextField("Place or address", text: $text, prompt: Text("Place or address").foregroundStyle(Color.soft))
                .focused($isTyping)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { model.go(to: text) }
                .onChange(of: text) { search.update(text) }
            if isSearching {
                Button("Clear", systemImage: "xmark.circle.fill") {
                    text = ""
                    isTyping = false
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.soft)
                .frame(width: 44, height: 44)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, isSearching ? 4 : 16)
        .frame(minHeight: 52)
        .background(Color.fill, in: .rect(cornerRadius: 14, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { isTyping = true }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
            if let issue = search.issue {
                ContentUnavailableView(
                    issue.title, systemImage: issue.symbol,
                    description: Text(issue.text).foregroundStyle(Color.soft))
            }
        }
    }

    // MARK: A loop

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

    // MARK: What will be said

    private var grades: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How corners are called").font(.title2.bold())
            GradeScale()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var demo: some View {
        Button("Try a demo road") { model.startDemo() }.buttonStyle(.secondary)
    }

    private var words: some View {
        NavigationStack {
            ScrollView { WordList().padding(16) }
                .background(Color.card)
                .navigationTitle("The words")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { showsWords = false } }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(440), .large])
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
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .ignoresSafeArea(.container, edges: .horizontal) // the clock's column does not reach down here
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
