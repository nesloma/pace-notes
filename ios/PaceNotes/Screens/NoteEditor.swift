import PaceNotesCore
import SwiftUI

/// Corrects one corner's note. Every change applies at once.
struct NoteEditor: View {
    private static let remarks = ["crest", "bump", "narrow", "don’t cut", "junction"]

    @Binding var id: String
    let ids: [String]
    /// Beside the list, where there is nothing to close.
    var isPane = false

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.room) private var room
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var remark = ""
    @FocusState private var isTyping: Bool

    /// A small phone on its side.
    private var isShort: Bool { room.isWide && !room.isBig }

    /// Beside the drawings, not the title: very large text needs its room, and beside the list it lies under the
    /// navigation bar, which would take the touches.
    private var hasLowArrows: Bool { isPane || typeSize.isAccessibilitySize }

    var body: some View {
        if let corner = model.corners.first(where: { $0.id == id }) {
            // With very large text all of it scrolls, but for Done.
            let isLarge = typeSize.isAccessibilitySize
            VStack(spacing: 16) {
                if !isLarge { header(corner) }
                if isShort {
                    HStack(alignment: .top, spacing: 16) {
                        if !isTyping {
                            VStack(spacing: 8) { drawings(corner) }.containerRelativeFrame(.horizontal) { w, _ in w / 3 }
                        }
                        ScrollView { fields(corner) }
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            if isLarge { header(corner) }
                            arrows(around: HStack(spacing: 8) { drawings(corner) }, if: hasLowArrows)
                            fields(corner)
                            if isPane || isLarge { reset(corner) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                if !isPane && !isTyping { // the keyboard leaves no room for these
                    HStack(spacing: 10) {
                        if !isLarge { reset(corner) }
                        Button("Done") { dismiss() }.buttonStyle(.main)
                    }
                }
            }
            .contentMargins(.bottom, 16, for: .scrollContent) // keeps all of the remark's box above the keyboard
            .padding(isPane ? [.top, .horizontal] : .all, 16)
            .presentationBackground(Color.card)
            .onChange(of: id, initial: true) { remark = corner.remark ?? "" }
        }
    }

    private func reset(_ corner: Corner) -> some View {
        Button("Reset to map") {
            model.resetNote(id)
            if let crest = crest(in: corner) { model.setCalled(crest, true) }
            remark = ""
        }
        .buttonStyle(.quiet)
        .disabled(!corner.reviewed && crest(in: corner)?.muted != true)
    }

    /// Turned off, it is no longer part of the note, but it is still there.
    private func crest(in corner: Corner) -> Crest? {
        guard let route = model.plan?.route, corner.entry <= corner.exit else { return nil }
        return model.corrected(route).crests.first { (corner.entry...corner.exit).contains($0.entry) }
    }

    private func header(_ corner: Corner) -> some View {
        let title = VStack(spacing: 2) {
            Text(corner.line(model.preferences.wording)).font(.title2.bold())
            Text("\((ids.firstIndex(of: id) ?? 0) + 1) of \(ids.count), \(roadText(corner.entry)) from the start")
                .font(.subheadline)
                .foregroundStyle(Color.soft)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1) // or nothing else would be in view
        return arrows(around: title, if: !hasLowArrows)
    }

    @ViewBuilder
    private func arrows(around content: some View, if isHere: Bool) -> some View {
        if isHere {
            HStack {
                step(-1, "chevron.left", "Previous corner")
                content
                step(1, "chevron.right", "Next corner")
            }
        } else {
            content
        }
    }

    private func step(_ by: Int, _ symbol: String, _ label: String) -> some View {
        let to = (ids.firstIndex(of: id) ?? 0) + by
        return Button { id = ids[to] } label: {
            Image(systemName: symbol).font(.title3.weight(.semibold)).frame(width: 44, height: 44)
        }
        .disabled(!ids.indices.contains(to))
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func drawings(_ corner: Corner) -> some View {
        if let path = model.plan?.route.path {
            tile("The road", Sign(corner, on: path), .fill).foregroundStyle(Color.ink)
        }
        Button { model.hear([corner]) } label: {
            tile("Your note", Sign(corner), .grade(corner.tightGrade)).foregroundStyle(Color.coal)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.coal)
                        .padding(10)
                }
        }
        .buttonStyle(.pressed)
        .accessibilityLabel("Hear your note")
    }

    private func tile(_ caption: String, _ sign: Sign, _ color: Color) -> some View {
        VStack(spacing: 0) {
            CornerSign(sign).frame(width: isPane ? 72 : 96, height: isPane ? 72 : 96)
            Text(caption).font(.footnote)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(color, in: .rect(cornerRadius: 12))
    }

    private func fields(_ corner: Corner) -> some View {
        VStack(alignment: .leading, spacing: isShort ? 12 : 16) { // so that what is further down peeps out
            Picker("Direction", selection: value(corner, \.dir)) {
                Text("Left").tag(Direction.left)
                Text("Right").tag(Direction.right)
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 8) {
                caption("Grade, 1 is tightest")
                HStack(spacing: 6) {
                    ForEach(1...6, id: \.self) { grade in gradeButton(grade, corner) }
                }
            }

            Picker("Shape", selection: value(corner, \.shape)) {
                Text("Curve").tag(PaceNotesCore.Shape?.none)
                Text("Square").tag(PaceNotesCore.Shape?.some(.square))
                Text("Hairpin").tag(PaceNotesCore.Shape?.some(.hairpin))
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 8) {
                caption("Remark, said after the note")
                TextField("None", text: $remark, prompt: Text("None").foregroundStyle(Color.soft))
                    .focused($isTyping)
                    .submitLabel(.done)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(Color.fill, in: .rect(cornerRadius: 10))
                    .onChange(of: remark) {
                        if remark.count > 80 { remark = String(remark.prefix(80)) }
                        if remark != corner.remark ?? "" { change(corner) { $0.remark = remark } }
                    }
                Flow(spacing: 8) {
                    ForEach(Self.remarks, id: \.self) { word in
                        let isChosen = remark == word
                        Button(word) { remark = isChosen ? "" : word }
                            .buttonStyle(.plain)
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .foregroundStyle(isChosen ? Color.card : .ink)
                            .background(isChosen ? Color.ink : .fill, in: .capsule)
                            .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
            }

            Toggle("Call this corner", isOn: Binding(
                get: { !corner.muted }, set: { on in change(corner) { $0.muted = !on } }))
            .tint(.green)
            if let crest = crest(in: corner) {
                Toggle("Call its crest", isOn: Binding(get: { !crest.muted }, set: { model.setCalled(crest, $0) }))
                    .tint(.green)
                    .disabled(corner.muted)
            }
        }
        .padding(2) // room for the chosen grade's outline
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color.soft)
    }

    private func gradeButton(_ grade: Int, _ corner: Corner) -> some View {
        let isChosen = corner.grade == grade
        return Button {
            change(corner) {
                $0.grade = grade
                if grade > 2 { $0.shape = nil }
            }
            if let corner = model.corners.first(where: { $0.id == id }) { model.hear([corner]) }
        } label: {
            Text("\(grade)")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(Color.coal)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.grade(grade), in: .rect(cornerRadius: 8))
                .padding(2)
                .overlay {
                    if isChosen { RoundedRectangle(cornerRadius: 10).stroke(Color.ink, lineWidth: 3) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Grade \(grade)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func value<Value>(_ corner: Corner, _ key: WritableKeyPath<Corner, Value>) -> Binding<Value> {
        Binding(get: { corner[keyPath: key] }, set: { new in change(corner) { $0[keyPath: key] = new } })
    }

    private func change(_ corner: Corner, _ edit: (inout Corner) -> Void) {
        var edited = corner
        edit(&edited)
        model.save(edited)
    }
}

/// Lays views out in rows, like words.
private struct Flow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let spots = place(subviews, width)
        let bottom = zip(spots, subviews).map { $0.y + $1.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: bottom)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (spot, view) in zip(place(subviews, bounds.width), subviews) {
            view.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), proposal: .unspecified)
        }
    }

    private func place(_ subviews: Subviews, _ width: CGFloat) -> [CGPoint] {
        var (x, y, row) = (CGFloat(0), CGFloat(0), CGFloat(0))
        return subviews.map { view in
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { (x, y, row) = (0, y + row + spacing, 0) }
            defer { (x, row) = (x + size.width + spacing, max(row, size.height)) }
            return CGPoint(x: x, y: y)
        }
    }
}
