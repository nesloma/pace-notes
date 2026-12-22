import PaceNotesCore
import SwiftUI

/// Compare the planned routes and start one.
struct RouteScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        if let plan = model.plan {
            GeometryReader { space in
                if height == .compact {
                    HStack(spacing: 0) {
                        map
                        choices(plan).frame(width: max(320, space.size.width * 0.46))
                    }
                } else {
                    VStack(spacing: 0) {
                        map.frame(minHeight: 236)
                        choices(plan).frame(maxHeight: space.size.height * 0.6).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .background(Color.card)
            .navigationTitle(plan.title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private var map: some View {
        if var route = model.plan?.route {
            let _ = route.corners = model.corners
            VStack(spacing: 0) {
                RouteMap(route: route).accessibilityLabel("Map of the route")
                GradeKey()
            }
        }
    }

    private func choices(_ plan: Plan) -> some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                rows(plan)
                ScrollView { rows(plan) }
            }
            Divider().overlay(Color.line)
            VStack(spacing: 12) {
                Text("Notes are drafts read from the map. They can’t see grip, surface or traffic. Road laws apply.")
                    .font(.footnote)
                    .foregroundStyle(Color.soft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ButtonPair {
                    Button("Check notes") { model.path.append(.notes) }.buttonStyle(.secondary)
                    Button("Start") { model.startDrive() }.buttonStyle(.main)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func rows(_ plan: Plan) -> some View {
        VStack(spacing: 0) {
            ForEach(plan.options) { option in
                let isSelected = option.id == plan.selected
                Divider().overlay(Color.line)
                Button { model.select(option) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.system(size: 26))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label).font(.body.weight(.semibold))
                            Text(facts(option.route))
                                .font(.subheadline)
                                .foregroundStyle(isSelected ? Color.ink : .soft)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(minHeight: 68)
                    .background(isSelected ? Color.fill : .clear)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func facts(_ route: Route) -> String {
        let corners = model.corrected(route).filter { !$0.muted }
        let count = corners.count == 1 ? "1 corner" : "\(corners.count) corners"
        let tight = corners.filter(\.isTight).count
        return "\(milesText(route.path.length)), \(durationText(route.duration)), \(count), \(tight) tight"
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
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity, minHeight: 20)
                        .background(Color.grade(grade), in: .rect(cornerRadius: 3))
                }
            }
            Text("Gentlest")
        }
        .font(.footnote)
        .foregroundStyle(Color.soft)
        .padding(.horizontal, 16)
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grade 1 is the tightest, 6 the gentlest")
    }
}
