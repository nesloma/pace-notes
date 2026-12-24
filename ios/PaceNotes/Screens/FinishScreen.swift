import PaceNotesCore
import SwiftUI

/// How the drive went. No speeds and no comparisons: this is not a race.
struct FinishScreen: View {
    let summary: AppModel.Summary

    @Environment(AppModel.self) private var model
    @Environment(\.room) private var room
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var file: URL?
    @State private var showsNotes = false

    private var isDemo: Bool { summary.route.kind == .demo }

    var body: some View {
        GeometryReader { space in
            if room.isBig && room.isWide {
                Halves { map } second: { result(isWide: false) }
            } else if room.isBig {
                VStack(spacing: 0) {
                    map.frame(height: space.fold?.midY ?? space.size.height / 2)
                    result(isWide: true)
                }
            } else {
                result(isWide: room.isWide).column()
            }
        }
        .background(Color.card)
        .task { file = try? summary.recording?.file() }
        .fullScreenCover(isPresented: $showsNotes) {
            NavigationStack {
                // With a symbol it stands where Back does, clear of the editor beside the list.
                NotesScreen().toolbar { Button("Done", systemImage: "checkmark") { showsNotes = false } }
            }
        }
    }

    private var map: some View {
        RouteMap(route: summary.route).ignoresSafeArea().accessibilityLabel("Map of the route")
    }

    private func result(isWide: Bool) -> some View {
        let isLarge = typeSize.isAccessibilitySize
        let isSplit = isWide && !isLarge
        let parts = isSplit
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
        func all(tallest: CGFloat) -> some View {
            parts {
                VStack(alignment: .leading, spacing: 16) {
                    title
                    called
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                corners(tallest: tallest)
                if isLarge { VStack(spacing: 10) { others } }
            }
            .padding(16)
        }
        return VStack(spacing: 0) {
            // Lower bars rather than something out of sight.
            ViewThatFits(in: .vertical) {
                ForEach([140, 110, 90, 70, 50], id: \.self) { all(tallest: $0) }
                ScrollView { all(tallest: 140) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            Group {
                if isSplit {
                    HStack(spacing: 10) {
                        others
                        done
                    }
                } else {
                    VStack(spacing: 10) {
                        if !isLarge { HStack(spacing: 10) { others } }
                        done
                    }
                }
            }
            .padding(16)
        }
    }

    /// Nothing after the demo: its road is not real.
    @ViewBuilder
    private var others: some View {
        if !isDemo { Button("Fix notes") { showsNotes = true }.buttonStyle(.secondary) }
        if let file { ShareLink("Share recording", item: file).labelStyle(.titleOnly).buttonStyle(.secondary) }
    }

    private var done: some View {
        Button(isDemo ? "Choose a real road" : "Done") { model.closeSummary() }.buttonStyle(.main)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.finished ? "Finish" : "Drive ended").foregroundStyle(Color.soft)
            Text(summary.route.name).font(.largeTitle.bold())
            Text("\(milesText(summary.stats.distance)) in \(clockText(summary.stats.time))")
                .font(.title3)
                .foregroundStyle(Color.soft)
        }
    }

    private var called: some View {
        let count = summary.stats.called
        let all = summary.route.corners.filter { !$0.muted }.count
        let words = count < all ? "of \(all) corners called" : count == 1 ? "corner called" : "corners called"
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(count)").font(.system(size: 120, weight: .heavy)).minimumScaleFactor(0.5).lineLimit(1)
            Text(words).font(.title2.bold())
        }
        .accessibilityElement(children: .combine)
    }

    private func corners(tallest: CGFloat) -> some View {
        let counts = (1...6).map { grade in summary.route.corners.filter { $0.tightGrade == grade && !$0.muted }.count }
        let most = max(1, counts.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Corners on this route").font(.headline)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(1...6, id: \.self) { grade in
                    let count = counts[grade - 1]
                    VStack(spacing: 4) {
                        Text("\(count)")
                        Rectangle().fill(Color.grade(grade)).frame(height: tallest * CGFloat(count) / CGFloat(most))
                        Rectangle().fill(Color.ink).frame(height: 2).padding(.horizontal, -2)
                        Text("\(grade)").font(.body.weight(.heavy))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Grade \(grade), \(counted(count, "corner"))")
                }
            }
            GradeEnds().accessibilityHidden(true)
        }
    }
}
