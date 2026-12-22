import PaceNotesCore
import SwiftUI

/// Every corner in order, to check and correct while parked.
struct NotesScreen: View {
    private enum Filter: String, CaseIterable {
        case all = "All", tight = "Tight, 1–3", changed = "Changed"
    }

    private struct Row: Identifiable {
        var corner: Corner
        var link: String
        var runsOn: Bool // the next corner follows straight away
        var id: String { corner.id }
    }

    @Environment(AppModel.self) private var model
    @State private var filter = Filter.all
    @State private var editing: Editing?

    private struct Editing: Identifiable {
        var id: String
        /// The corners to step through: fixed, so that an edit cannot drop one from under the editor.
        var ids: [String]
    }

    var body: some View {
        let corners = model.corners
        let rows = rows(corners)
        List {
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.card)
            .listRowSeparator(.hidden)
            ForEach(rows) { row in
                Button { editing = Editing(id: row.id, ids: rows.map(\.id)) } label: { label(row) }
                    .listRowBackground(Color.card)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(row.runsOn ? .hidden : .visible, edges: .bottom)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if rows.isEmpty {
                Text(filter == .changed ? "You haven’t changed any notes." : "No tight corners on this route.")
                    .foregroundStyle(Color.soft)
            }
        }
        .column()
        .background(Color.card)
        .navigationTitle(corners.count == 1 ? "1 corner" : "\(corners.count) corners")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { NoteEditor(id: $0.id, ids: $0.ids) }
        #if DEBUG
        .onAppear { if model.showsEditor { editing = Editing(id: "c10", ids: rows.map(\.id)) } }
        #endif
    }

    private func rows(_ corners: [Corner]) -> [Row] {
        let links = corners.indices.map { linkText(from: $0 > 0 ? corners[$0 - 1] : nil, to: corners[$0]) }
        return corners.indices.compactMap { i in
            let corner = corners[i]
            switch filter {
            case .all: return Row(corner: corner, link: links[i], runsOn: i + 1 < links.count && links[i + 1] == "into")
            case .tight where !corner.isTight, .changed where !corner.reviewed: return nil
            default: return Row(corner: corner, link: milesText(corner.entry), runsOn: false)
            }
        }
    }

    private func label(_ row: Row) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(row.link).foregroundStyle(Color.soft).frame(width: 60, alignment: .leading).lineLimit(1)
                content(row)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(row.link).foregroundStyle(Color.soft)
                HStack(spacing: 12) { content(row) }
            }
        }
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func content(_ row: Row) -> some View {
        let corner = row.corner
        CornerSign(corner)
            .frame(width: 60, height: 60)
            .foregroundStyle(Color.coal)
            .background(Color.grade(corner.tightGrade))
            .opacity(corner.muted ? 0.35 : 1)
        VStack(alignment: .leading, spacing: 2) {
            Text(corner.line(model.preferences.wording)).font(.title3.weight(.semibold)).strikethrough(corner.muted)
            if corner.reviewed {
                Text(corner.muted ? "Not called" : "Changed").font(.subheadline).foregroundStyle(Color.soft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right").foregroundStyle(Color.soft).accessibilityHidden(true)
    }
}
