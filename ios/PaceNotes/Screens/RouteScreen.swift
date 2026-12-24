import PaceNotesCore
import SwiftUI

/// Compare the planned routes and start one.
struct RouteScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.room) private var room
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let plan = model.plan {
            GeometryReader { space in
                let hasProfile = room.isBig || space.size.height > 620
                if room.isWide {
                    Halves(least: 340) { road(plan, hasProfile) } second: { choices(plan, hasProfile, fills: true) }
                } else if typeSize.isAccessibilitySize {
                    choices(plan, false, fills: true)
                } else if room.isBig {
                    VStack(spacing: 0) {
                        road(plan, hasProfile).frame(height: space.fold?.midY ?? space.size.height / 2)
                        choices(plan, hasProfile, fills: true)
                    }
                } else {
                    VStack(spacing: 0) {
                        road(plan, hasProfile).frame(minHeight: hasProfile ? 300 : 200)
                        choices(plan, hasProfile, fills: false)
                            .frame(maxHeight: space.size.height * 0.66)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .background(Color.card)
            .navigationTitle(plan.title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// The road from above and, where there is room, from the side, and what the colours mean.
    private func road(_ plan: Plan, _ hasProfile: Bool) -> some View {
        let route = model.corrected(plan.route)
        return VStack(spacing: 0) {
            RouteMap(route: route).accessibilityLabel("Map of the route")
            if hasProfile {
                RoadProfile(route: route, heights: plan.option.heights, search: model.crestSearch)
                    .frame(height: model.crestSearch == .off ? 12 : room.isBig ? 120 : 88)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
            GradeKey()
        }
    }

    private func choices(_ plan: Plan, _ hasProfile: Bool, fills: Bool) -> some View {
        let hasLargeText = typeSize.isAccessibilitySize
        func choice(notes: Int) -> some View {
            VStack(spacing: 0) {
                rows(plan, hasProfile)
                Rule()
                FirstNotes(notes: model.notes.filter { !$0.muted }.prefix(notes), path: plan.route.path)
            }
        }
        return VStack(spacing: 0) {
            if hasLargeText {
                // Everything scrolls, but for Start.
                ScrollView {
                    if !room.isWide { road(plan, false).frame(height: 200).allowsHitTesting(false) }
                    choice(notes: 1)
                    VStack(spacing: 16) {
                        safety
                        check
                    }
                    .padding(16)
                }
            } else {
                ViewThatFits(in: .vertical) {
                    // As many of the first notes as there is room for.
                    if fills { ForEach([4, 3, 2], id: \.self) { choice(notes: $0) } }
                    choice(notes: 1)
                    ScrollView { choice(notes: 1) }
                }
                .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
            }
            Rule()
            VStack(spacing: 12) {
                if !hasLargeText { safety }
                HStack(spacing: 10) {
                    if !hasLargeText { check }
                    Button("Start") { model.startDrive() }.buttonStyle(.main)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var check: some View {
        Button("Check notes") { model.path.append(.notes) }.buttonStyle(.secondary)
    }

    private var safety: some View {
        Text("Notes are drafts read from the map. They can’t see grip, surface or traffic. Road laws apply.")
            .font(.footnote)
            .foregroundStyle(Color.soft)
            .fixedSize(horizontal: false, vertical: true) // never cut short, however large the text
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ plan: Plan, _ hasProfile: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(plan.options) { option in
                let isSelected = option.id == plan.selected
                Rule()
                Button { model.select(option) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.system(size: 26))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label).font(.body.weight(.semibold))
                            // Without the side view, the search for crests is told of here.
                            Text(facts(option.route, isSelected && !hasProfile ? model.crestSearch.text : nil))
                                .font(.subheadline)
                                .foregroundStyle(isSelected ? Color.ink : .soft)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(minHeight: room.isWide && !room.isBig ? 56 : 68)
                    .background(isSelected ? Color.fill : .clear, ignoresSafeAreaEdges: [])
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func facts(_ route: Route, _ search: String?) -> String {
        let route = model.corrected(route)
        let corners = route.calledCorners
        let crests = route.crests.filter { !$0.muted }.count
        let facts = [
            milesText(route.path.length), durationText(route.duration), counted(corners.count, "corner"),
            "\(corners.filter(\.isTight).count) tight",
        ]
        let last = search.map { $0.prefix(1).lowercased() + $0.dropFirst() } ?? counted(crests, "crest")
        return (facts + (search != nil || crests > 0 ? [last] : [])).joined(separator: ", ")
    }
}

/// What will be called first: which way to set off, and a check that the voice can be heard in the car.
private struct FirstNotes: View {
    let notes: ArraySlice<any Note>
    let path: PaceNotesCore.Path

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(notes.enumerated()), id: \.element.id) { i, note in
                HStack(spacing: 12) {
                    NoteSign(note: note, path: path, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i == 0 ? "First, in \(roadText(note.entry))" : gap(from: notes[i - 1], to: note))
                            .font(.subheadline)
                            .foregroundStyle(Color.soft)
                        Text(note.listLine(model.preferences.wording)).font(.body.weight(.semibold)).lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if i == 0 { hear(note) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
        .padding(.vertical, 6)
    }

    private func gap(from previous: any Note, to note: any Note) -> String {
        let link = linkText(from: previous, to: note)
        return link == "into" ? "Straight after" : "Then, after \(link)"
    }

    private func hear(_ note: any Note) -> some View {
        Button {
            model.preferences.sound = true
            model.hear([note])
        } label: {
            Label(
                model.preferences.sound ? "Hear it" : "Voice is off",
                systemImage: model.preferences.sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
            .font(.body.weight(.semibold))
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Color.fill, in: .capsule)
        }
        .buttonStyle(.pressed)
        .accessibilityHint(model.preferences.sound ? "" : "Turns the voice on")
    }
}

private struct GradeKey: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Tightest")
            HStack(spacing: 2) {
                ForEach(1...6, id: \.self) { grade in
                    Text("\(grade)")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(Color.coal)
                        .frame(maxWidth: .infinity, minHeight: 20)
                        .background(Color.grade(grade), in: .rect(cornerRadius: 3))
                }
            }
            Text("Gentlest")
        }
        .font(.footnote)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) // it is part of the picture
        .foregroundStyle(Color.soft)
        .padding(.horizontal, 16)
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grade 1 is the tightest, 6 the gentlest")
    }
}
