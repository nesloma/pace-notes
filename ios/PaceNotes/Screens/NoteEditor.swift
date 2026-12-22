import PaceNotesCore
import SwiftUI

/// Corrects one corner's note. Every change applies at once.
struct NoteEditor: View {
    private static let remarks = ["crest", "bump", "narrow", "don’t cut", "junction"]

    @State var id: String
    let ids: [String]

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var remark = ""

    var body: some View {
        if let corner = model.corners.first(where: { $0.id == id }) {
            VStack(spacing: 16) {
                header(corner)
                if height == .compact {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 8) { drawings(corner) }.containerRelativeFrame(.horizontal) { w, _ in w / 3 }
                        ScrollView { fields(corner) }
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            HStack(spacing: 8) { drawings(corner) }
                            fields(corner)
                        }
                    }
                }
                ButtonPair {
                    Button("Reset to map") {
                        model.resetNote(id)
                        remark = ""
                    }
                    .buttonStyle(.quiet)
                    .disabled(!corner.reviewed)
                    Button("Done") { dismiss() }.buttonStyle(.main)
                }
            }
            .padding(16)
            .presentationBackground(Color.card)
            .onChange(of: id, initial: true) { remark = corner.remark ?? "" }
        }
    }

    private func header(_ corner: Corner) -> some View {
        HStack {
            step(-1, "chevron.left", "Previous corner")
            VStack(spacing: 2) {
                Text(corner.line(model.preferences.wording)).font(.title2.bold())
                Text("\(milesText(corner.entry)) from the start").font(.subheadline).foregroundStyle(Color.soft)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            step(1, "chevron.right", "Next corner")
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
            tile("The road", Sign(corner, on: path), Color(0xE3E3E8))
        }
        tile("Your note", Sign(corner), .grade(corner.tightGrade))
    }

    private func tile(_ caption: String, _ sign: Sign, _ color: Color) -> some View {
        VStack(spacing: 0) {
            CornerSign(sign).frame(width: 96, height: 96)
            Text(caption).font(.footnote)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Color.coal)
        .background(color, in: .rect(cornerRadius: 12))
    }

    private func fields(_ corner: Corner) -> some View {
        VStack(alignment: .leading, spacing: 16) {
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
                TextField("None", text: $remark)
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
