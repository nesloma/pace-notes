import PaceNotesCore
import SwiftUI

/// Every corner in order, to check and correct while parked, with the crests and turns between them.
struct NotesScreen: View {
    private enum Filter: String, CaseIterable {
        case all = "All", tight = "Tight, 1–3", changed = "Changed"
    }

    private struct Row: Identifiable {
        var note: any Note
        /// The road leading to it, or how far along the route it is.
        var place: String
        var runsOn = false // the next one follows straight away
        var id: String { note.id }
    }

    private struct Editing {
        var id: String
        /// The corners to step through: fixed, so that an edit cannot drop one from under the editor.
        var ids: [String]
    }

    @Environment(AppModel.self) private var model
    @Environment(\.room) private var room
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter = Filter.all
    @State private var editing: Editing?

    /// The editor has its own half of an open Duo. Elsewhere it is a sheet, on the same corner after folding.
    private var hasPane: Bool { room.isWide && room.isBig }

    var body: some View {
        let rows = rows(model.notes)
        let corners = rows.filter { $0.note is Corner }.map(\.id)
        let shown = editing ?? corners.first.map { Editing(id: $0, ids: corners) }
        Group {
            if hasPane {
                Halves {
                    list(rows, corners, chosen: shown?.id)
                } second: {
                    if let shown {
                        // From the top of the window, so that it stays put when the title scrolls away. Very large
                        // text scrolls itself, and has to stay clear of the title.
                        editor(shown).padding(.top, 16).background(Color.card)
                            .ignoresSafeArea(.container, edges: typeSize.isAccessibilitySize ? [] : .top)
                    }
                }
            } else {
                list(rows, corners, chosen: nil).column()
            }
        }
        .background(hasPane ? Color.ground : .card)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(
            get: { !hasPane && editing != nil }, set: { if !$0 && !hasPane { editing = nil } })
        ) {
            if let editing { editor(editing) }
        }
        #if DEBUG
        .onAppear { if model.showsEditor { editing = Editing(id: "c10", ids: corners) } }
        #endif
    }

    private var title: String {
        let corners = counted(model.notes.filter { $0 is Corner }.count, "corner")
        let crests = model.plan.map { model.corrected($0.route).crests.count } ?? 0
        return crests > 0 ? "\(corners), \(counted(crests, "crest"))" : corners
    }

    private func editor(_ shown: Editing) -> some View {
        NoteEditor(
            id: Binding(get: { shown.id }, set: { editing = Editing(id: $0, ids: shown.ids) }), ids: shown.ids,
            isPane: hasPane)
    }

    // MARK: The list

    private func list(_ rows: [Row], _ corners: [String], chosen: String?) -> some View {
        let plain = hasPane ? Color.ground : .card
        let insets = EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
        return ScrollViewReader { scroll in
            List {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    if filter == .all, let search = model.crestSearch.text {
                        Text(search).font(.subheadline).foregroundStyle(Color.soft)
                    }
                }
                .listRowBackground(plain)
                .listRowInsets(insets)
                .listRowSeparator(.hidden)
                ForEach(rows) { row in
                    Group {
                        if let crest = row.note as? Crest {
                            label(row) {
                                words(crest, crest.muted ? "Not called" : nil)
                                Toggle("Call this crest", isOn: Binding(
                                    get: { !crest.muted }, set: { model.setCalled(crest, $0) }))
                                .labelsHidden()
                                .tint(.green)
                            }
                        } else if let corner = row.note as? Corner {
                            Button { editing = Editing(id: row.id, ids: corners) } label: {
                                label(row) {
                                    words(corner, corner.muted ? "Not called" : corner.reviewed ? "Changed" : nil)
                                    if !hasPane {
                                        Image(systemName: "chevron.right")
                                            .foregroundStyle(Color.soft)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(row.id == chosen ? .isSelected : [])
                        } else {
                            label(row) { words(row.note, nil) }.accessibilityElement(children: .combine)
                        }
                    }
                    .listRowBackground(row.id == chosen ? Color.fill : plain)
                    .listRowInsets(insets)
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
            .onChange(of: chosen) { if let chosen { withAnimation { scroll.scrollTo(chosen) } } }
        }
    }

    private func rows(_ notes: [any Note]) -> [Row] {
        switch filter {
        case .all:
            // As they are spoken: from the end of the last one that is called.
            var last: (any Note)?
            var rows: [Row] = []
            for note in notes {
                rows.append(Row(note: note, place: linkText(from: last, to: note)))
                if rows.count > 1 { rows[rows.count - 2].runsOn = rows[rows.count - 1].place == "into" }
                if !note.muted { last = note }
            }
            return rows
        case .tight:
            return notes.filter { ($0 as? Corner)?.isTight == true }.map { Row(note: $0, place: roadText($0.entry)) }
        case .changed:
            return notes.filter { ($0 as? Corner)?.reviewed ?? $0.muted }
                .map { Row(note: $0, place: roadText($0.entry)) }
        }
    }

    private func label(_ row: Row, @ViewBuilder _ content: () -> some View) -> some View {
        let content = HStack(spacing: 12) {
            if let path = model.plan?.route.path { NoteSign(note: row.note, path: path, size: 60) }
            content()
        }
        let place = Text(row.place).foregroundStyle(Color.soft)
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    place
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 12) {
                    place.lineLimit(1).minimumScaleFactor(0.7).frame(width: 60, alignment: .leading)
                    content
                }
            }
        }
        .frame(minHeight: 60)
        .contentShape(.rect)
    }

    private func words(_ note: any Note, _ state: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(note.line(model.preferences.wording)).font(.title3.weight(.semibold)).strikethrough(note.muted)
            if let road = (note as? Turn)?.road { Text(road).font(.subheadline).foregroundStyle(Color.soft) }
            if let state { Text(state).font(.subheadline).foregroundStyle(Color.soft) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
