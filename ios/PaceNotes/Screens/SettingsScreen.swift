import PaceNotesCore
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.room) private var room

    var body: some View {
        Group {
            if room.isWide {
                Halves { Form { voice }.padding(.trailing, 16) } second: { Form { roads }.padding(.leading, 16) }
            } else {
                Form {
                    voice
                    roads
                }
            }
        }
        .tint(.green)
        .scrollContentBackground(.hidden)
        .background(Color.ground)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var voice: some View {
        @Bindable var model = model
        section("Voice", """
            George is a computer voice. His notes are stored in the app, so he needs no signal. Notes with a remark \
            you typed yourself are read in your iPhone’s own voice.
            """) {
            Toggle("Speak the notes", isOn: $model.preferences.sound)
            Button { model.hear([Corner.example(grade: 4), Corner.example(grade: 2)]) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hear George").foregroundStyle(Color.ink)
                        Text("Set the volume before you drive.").font(.subheadline).foregroundStyle(Color.soft)
                    }
                    Spacer()
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.ink)
                }
                .frame(minHeight: 44)
            }
        }
        section("Wording", "1 is the tightest corner, 6 the gentlest.") {
            Picker("Wording", selection: $model.preferences.wording) {
                Text("“Left 3”").tag(Wording.numeric)
                Text("“Left medium”").tag(Wording.descriptive)
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private var roads: some View {
        @Bindable var model = model
        section("Routes", "Picks the route with more bends when there is a choice.") {
            Toggle("Prefer winding routes", isOn: $model.preferences.prefersWinding)
        }
        section(nil, """
            To find them, the app sends the route you have selected to the US Geological Survey, which answers with \
            the height of the ground. It sends no other route, and leaves out the first and last 300 metres. Only \
            roads in the US have these heights. When this is off, nothing is sent.
            """) {
            Toggle("Find crests", isOn: $model.preferences.findsCrests)
        }
    }

    /// The system's own grey is too pale to read easily.
    private func section(_ title: String?, _ note: String, @ViewBuilder _ content: () -> some View) -> some View {
        Section(content: content) {
            if let title { Text(title).foregroundStyle(Color.soft) }
        } footer: {
            Text(note).foregroundStyle(Color.soft)
        }
    }
}
