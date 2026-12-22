import PaceNotesCore
import SwiftUI

/// How the drive went. No speeds and no comparisons: this is not a race.
struct FinishScreen: View {
    let summary: AppModel.Summary

    @Environment(AppModel.self) private var model
    @Environment(\.verticalSizeClass) private var height
    @State private var file: URL?
    @State private var showsNotes = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                let layout = height == .compact
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 32))
                layout {
                    VStack(alignment: .leading, spacing: 16) {
                        title
                        called
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    corners.frame(maxWidth: .infinity)
                }
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 10) {
                ButtonPair {
                    if summary.route.kind != .demo {
                        Button("Fix notes") { showsNotes = true }.buttonStyle(.secondary)
                    }
                    if let file {
                        ShareLink("Share recording", item: file).labelStyle(.titleOnly).buttonStyle(.secondary)
                    }
                }
                Button("Done") { model.closeSummary() }.buttonStyle(.main)
            }
            .padding(16)
        }
        .column()
        .background(Color.card)
        .task { file = try? summary.recording?.file() }
        .sheet(isPresented: $showsNotes) {
            NavigationStack {
                NotesScreen().toolbar { Button("Done") { showsNotes = false } }
            }
        }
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

    private var corners: some View {
        let counts = (1...6).map { grade in summary.route.corners.filter { $0.tightGrade == grade && !$0.muted }.count }
        let most = max(1, counts.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Corners on this route").font(.headline)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(1...6, id: \.self) { grade in
                    let count = counts[grade - 1]
                    VStack(spacing: 4) {
                        Text("\(count)")
                        Rectangle().fill(Color.grade(grade)).frame(height: 140 * CGFloat(count) / CGFloat(most))
                        Rectangle().fill(Color.ink).frame(height: 2).padding(.horizontal, -2)
                        Text("\(grade)").font(.body.weight(.heavy))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Grade \(grade), \(count == 1 ? "1 corner" : "\(count) corners")")
                }
            }
            GradeEnds().accessibilityHidden(true)
        }
    }
}
