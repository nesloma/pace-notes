import PaceNotesCore
import SwiftUI

/// Made to be read in half a second: which way, how tight, how far. Nothing on it moves about.
struct DriveScreen: View {
    let route: Route

    @Environment(AppModel.self) private var model
    @State private var isFollowing = true
    @State private var isNight = false

    var body: some View {
        GeometryReader { space in
            let insets = space.safeAreaInsets
            let size = CGSize(
                width: space.size.width + insets.leading + insets.trailing,
                height: space.size.height + insets.top + insets.bottom)
            let fold = space.fold?.offsetBy(dx: insets.leading, dy: insets.top)
            screen(DriveLayout(size, insets, fold: fold), insets)
                .frame(width: size.width, height: size.height)
                .ignoresSafeArea()
        }
        .background(Color.coal.ignoresSafeArea())
        .background { SystemNight(isNight: $isNight, place: model.view.s) }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .persistentSystemOverlays(.hidden)
        .onChange(of: pause?.title, initial: true) {
            if let pause { AccessibilityNotification.Announcement("\(pause.title). \(pause.detail)").post() }
        }
    }

    private var pause: Pause? { model.pause }

    // MARK: Layout

    private func screen(_ layout: DriveLayout, _ insets: EdgeInsets) -> some View {
        // One layout that changes direction, so that the map stays the same map when the phone is folded.
        let pages = layout.isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return HStack(spacing: 0) {
            pages {
                board(layout).frame(width: layout.board.width, height: layout.board.height)
                map
                if layout.side == nil {
                    Controls(isColumn: false)
                        .padding(8)
                        .padding(.bottom, max(0, insets.bottom - 8))
                }
            }
            if let side = layout.side {
                Controls(isColumn: true)
                    .padding(.bottom, max(20, insets.bottom))
                    .frame(width: side)
            }
        }
    }

    @ViewBuilder
    private func board(_ layout: DriveLayout) -> some View {
        if let pause {
            // Before setting off there is time to read, and the first note is the one to know.
            PauseBlock(
                pause: pause, layout: layout, first: model.hasSetOff ? nil : route.notes.first { !$0.muted && !($0 is Crest) },
                path: route.path, wording: model.preferences.wording, reroute: model.reroute)
        } else {
            Board(
                next: model.view.next, path: route.path, toFinish: route.path.length - model.view.s,
                wording: model.preferences.wording, isNight: isNight, layout: layout)
        }
    }

    private var map: some View {
        DriveMap(route: route, isNight: isNight, isFollowing: $isFollowing)
        .accessibilityLabel("Map")
        .overlay(alignment: .bottomTrailing) {
            if !isFollowing {
                Button { isFollowing = true } label: {
                    Image(systemName: "location.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.coal)
                        .frame(width: 56, height: 56)
                        .background(.white, in: .rect(cornerRadius: 14))
                }
                .padding(12)
                .accessibilityLabel("Recenter")
            }
        }
    }
}

/// The system's light or dark setting, which an always-dark screen hides from SwiftUI and from its window. It is
/// asked of the screen the window is on: the iPhone Duo has two, and changes between them during a drive.
private struct SystemNight: UIViewRepresentable {
    @Binding var isNight: Bool
    /// Only so that it looks again as the car moves: nothing tells of a change that the window does not take part in.
    let place: Double

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) {
        Task { @MainActor in // when it is in a window, and SwiftUI is not updating views
            guard let screen = view.window?.windowScene?.screen else { return }
            let night = screen.traitCollection.userInterfaceStyle == .dark
            if night != isNight { isNight = night }
        }
    }
}

// MARK: - The next corners

private struct Board: View {
    let next: [Drive.Upcoming]
    let path: PaceNotesCore.Path
    let toFinish: Double
    let wording: Wording
    let isNight: Bool
    let layout: DriveLayout

    var body: some View {
        VStack(spacing: 0) {
            if let first = next.first, let look = look(first) {
                if let turn = first.turn { sign(turn, look) } else if let corner = first.corner { sign(corner) }
                distance(first)
                countdown(first)
            } else {
                noMore
            }
            after
        }
        .padding(.top, layout.insets.top)
        .padding(.bottom, layout.insets.bottom)
        .lineLimit(1)
    }

    private func look(_ upcoming: Drive.Upcoming) -> SignLook? { SignLook(upcoming.note, on: path) }

    /// A junction: its arrow, and the way in words, on two lines if there are two.
    private func sign(_ turn: Turn, _ look: SignLook) -> some View {
        HStack(spacing: 0) {
            SignTile(look: look, isNight: isNight).frame(width: layout.sign, height: layout.sign)
            GeometryReader { rest in
                let words = turn.mark.split(separator: " ")
                let longest = max(4, words.map(\.count).max() ?? 0)
                let size = min(0.38 * layout.sign, 1.7 / CGFloat(longest) * rest.size.width)
                VStack(alignment: .leading, spacing: -0.15 * size) {
                    // "Take the exit" and the like would not fit a line each.
                    ForEach(words.indices, id: \.self) { Text(words[$0]) }
                }
                .font(.system(size: size, weight: .heavy))
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.leading, layout.insets.leading)
        .padding(.trailing, layout.insets.trailing)
        .frame(height: layout.signRow)
        .foregroundStyle(isNight ? look.nightInk : look.ink)
        .background(isNight ? Color.coal : look.color, ignoresSafeAreaEdges: [])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(turn.listLine(wording))
    }

    private func sign(_ corner: Corner) -> some View {
        HStack(spacing: 0) {
            CornerSign(corner).frame(width: layout.sign, height: layout.sign)
            GeometryReader { rest in
                let size = markSize(corner, rest.size.width)
                Text(corner.mark)
                    .font(.system(size: size, weight: .heavy))
                    .kerning(corner.mark.count > 1 ? -0.02 * size : 0)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.leading, layout.insets.leading)
        .padding(.trailing, layout.insets.trailing)
        .frame(height: layout.signRow)
        .foregroundStyle(isNight ? corner.color : .coal)
        // Not behind the clock, which would be unreadable on a pale grade.
        .background(isNight ? Color.coal : corner.color, ignoresSafeAreaEdges: [])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(corner.line(wording))
    }

    private func markSize(_ corner: Corner, _ width: CGFloat) -> CGFloat {
        min(layout.sign, (corner.shape != nil ? 0.25 : corner.mark.count > 1 ? 0.5 : 1.15) * width)
    }

    private func distance(_ upcoming: Drive.Upcoming) -> some View {
        HStack(spacing: 12) {
            Group {
                if upcoming.distance < 5 { number("Now", "") } else {
                    let (value, unit) = roadDistance(upcoming.distance)
                    number(value, unit)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            Words(upcoming, upcoming.rest, size: min(30, layout.words / 7), .trailing)
                .frame(maxWidth: layout.words, alignment: .trailing)
        }
        .padding(.leading, layout.insets.leading + 16)
        .padding(.trailing, max(16, layout.insets.trailing))
        .frame(height: layout.band)
        .accessibilityElement(children: .combine)
    }

    private func number(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.system(size: 0.8 * layout.band, weight: .heavy)).monospacedDigit()
            Text(unit).font(.system(size: 28, weight: .semibold))
        }
        .fixedSize()
    }

    /// The last 300 metres, as a length that needs no reading.
    private func countdown(_ upcoming: Drive.Upcoming) -> some View {
        GeometryReader { bar in
            (upcoming.corner?.color ?? .guideNight)
                .frame(width: bar.size.width * min(1, upcoming.distance / 300))
                .animation(.linear(duration: 0.1), value: upcoming.distance)
                .id(upcoming.id) // a new corner starts afresh
        }
        .frame(height: DriveLayout.bar)
        .background(Color.driveTrack, ignoresSafeAreaEdges: [])
        .accessibilityHidden(true)
    }

    private var noMore: some View {
        let (value, unit) = roadDistance(toFinish)
        return VStack(alignment: .leading, spacing: 4) {
            Text("No more corners").font(.system(size: 30, weight: .bold))
            number(value, "\(unit) to finish")
        }
        .padding(.leading, layout.insets.leading + 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: layout.signRow + layout.band + DriveLayout.bar)
        .accessibilityElement(children: .combine)
    }

    // MARK: After that

    private var after: some View {
        let cells = layout.isList ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let size = layout.isList ? layout.after / CGFloat(layout.count) : layout.after
        return cells {
            ForEach(1...layout.count, id: \.self) { i in
                Group {
                    if i >= next.count { Color.clear } else if layout.isList {
                        row(next[i - 1].note, next[i], size)
                    } else {
                        cell(next[i - 1].note, next[i], size)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay(alignment: layout.isList ? .top : .leading) {
                    if i > 1, i < next.count {
                        Color.driveLine.frame(width: layout.isList ? nil : 1, height: layout.isList ? 1 : nil)
                    }
                }
            }
        }
        .padding(.leading, layout.insets.leading)
        .padding(.trailing, layout.insets.trailing)
        .frame(height: layout.after)
    }

    private func cell(_ previous: any Note, _ upcoming: Drive.Upcoming, _ size: CGFloat) -> some View {
        HStack(spacing: 10) {
            smallSign(upcoming, 0.74 * size)
            VStack(alignment: .leading, spacing: -2) {
                Text(linkText(from: previous, to: upcoming.note)).font(.system(size: DriveLayout.text, weight: .semibold))
                HStack(spacing: 6) {
                    mark(upcoming, number: 0.46 * size, word: 0.34 * size)
                    if upcoming.crestWords != nil { CrestMark().frame(width: 0.32 * size, height: 0.2 * size) }
                }
            }
            .minimumScaleFactor(0.8)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Then \(upcoming.line(wording))")
    }

    /// Reads like a line of pace notes: the road to the corner, the corner, the rest of its note.
    private func row(_ previous: any Note, _ upcoming: Drive.Upcoming, _ size: CGFloat) -> some View {
        HStack(spacing: 14) {
            Text(linkText(from: previous, to: upcoming.note))
                .font(.system(size: 28, weight: .semibold))
                .monospacedDigit()
                .frame(width: 88, alignment: .trailing)
            smallSign(upcoming, 0.78 * size)
            mark(upcoming, number: 0.62 * size, word: 0.42 * size).fixedSize()
            Words(upcoming, upcoming.corner?.restBesideNumber ?? upcoming.rest, size: 24, .leading)
        }
        .padding(.leading, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Then \(upcoming.line(wording))")
    }

    /// A corner's number, or a turn in a word.
    private func mark(_ upcoming: Drive.Upcoming, number: CGFloat, word: CGFloat) -> some View {
        Text(upcoming.corner?.numberMark ?? upcoming.turn?.shortMark ?? "")
            .font(.system(size: upcoming.corner == nil ? word : number, weight: .heavy))
            .foregroundStyle(upcoming.corner?.color ?? .guideNight)
    }

    @ViewBuilder
    private func smallSign(_ upcoming: Drive.Upcoming, _ size: CGFloat) -> some View {
        if let look = look(upcoming) { SignTile(look: look, isNight: isNight).frame(width: size, height: size) }
    }
}

/// What the signs leave out of a note, and its crest.
private struct Words: View {
    let rest: String
    let crest: String?
    let size: CGFloat
    let side: HorizontalAlignment

    init(_ upcoming: Drive.Upcoming, _ rest: String, size: CGFloat, _ side: HorizontalAlignment) {
        (self.rest, crest, self.size, self.side) = (rest, upcoming.crestWords, size, side)
    }

    var body: some View {
        VStack(alignment: side, spacing: 0) {
            if !rest.isEmpty { Text(rest).lineLimit(crest == nil ? 3 : 2) }
            if let crest {
                HStack(spacing: 0.25 * size) {
                    CrestMark().frame(width: 1.3 * size, height: 0.8 * size).accessibilityHidden(true)
                    Text(crest)
                }
            }
        }
        .font(.system(size: size, weight: .bold))
        .multilineTextAlignment(side == .leading ? .leading : .trailing)
        .minimumScaleFactor(0.6)
    }
}

extension Drive.Upcoming {
    /// Where its crest is, seen from the corner. Nil once that is passed, or if a typed remark tells of it.
    var crestWords: String? {
        guard let crest, corner?.remark?.localizedCaseInsensitiveContains("crest") != true else { return nil }
        return crest >= distance ? "over crest" : "after crest"
    }

    /// What its sign leaves out.
    var rest: String { corner?.rest ?? turn?.rest ?? "" }

    /// The whole note, to be read out.
    func line(_ wording: Wording) -> String {
        note.listLine(wording) + (crestWords == "after crest" ? ", after crest" : "")
    }
}

private extension Corner {
    /// What a sign with only a number leaves out.
    var restBesideNumber: String { [shape?.rawValue ?? "", rest].filter { !$0.isEmpty }.joined(separator: " ") }
}

// MARK: - When notes are paused

private struct PauseBlock: View {
    let pause: Pause
    let layout: DriveLayout
    /// Shown while the car has yet to set off.
    let first: (any Note)?
    let path: PaceNotesCore.Path
    let wording: Wording
    let reroute: () -> Void

    var body: some View {
        let isShort = layout.board.height < 420
        VStack(alignment: .leading, spacing: isShort ? 10 : 16) {
            message(isShort).accessibilityElement(children: .combine)
            if pause.canReroute { button }
        }
        .padding(first == nil ? 24 : 16)
        .padding(.leading, layout.insets.leading)
        .padding(.trailing, layout.insets.trailing)
        .padding(.bottom, layout.insets.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(pause.tone.ink)
        .background(pause.tone.background, ignoresSafeAreaEdges: []) // not behind the clock
        .padding(.top, layout.insets.top)
    }

    /// Big enough to hit without looking for it.
    private var button: some View {
        Button(action: reroute) {
            Label("Reroute", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(Color.coal, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.pressed)
        .accessibilityHint("Finds another way from here")
    }

    private func message(_ isShort: Bool) -> some View {
        // Something else needs the room.
        let symbol: CGFloat = (isShort ? 80 : 112) / (first == nil && !(isShort && pause.canReroute) ? 1 : 2)
        return VStack(alignment: .leading, spacing: isShort ? 10 : 16) {
            Group {
                switch pause.symbol {
                case .target:
                    ZStack {
                        Circle().stroke(lineWidth: symbol * 0.1).frame(width: symbol * 0.84)
                        Circle().stroke(lineWidth: symbol * 0.1).frame(width: symbol * 0.32)
                    }
                case .system(let name):
                    Image(systemName: name).resizable().fontWeight(.heavy).scaledToFit()
                }
            }
            .frame(width: symbol, height: symbol)
            .accessibilityHidden(true)
            Text(pause.title)
                .font(.system(size: isShort ? 46 : 56, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
            Text(pause.detail).font(.title2).dynamicTypeSize(...DynamicTypeSize.accessibility1).minimumScaleFactor(0.7)
            if let first { note(first, isShort ? 72 : 112) }
        }
    }

    private func note(_ note: any Note, _ size: CGFloat) -> some View {
        HStack(spacing: 14) {
            NoteSign(note: note, path: path, size: size)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(note is Turn ? "First" : "First corner"), in \(roadText(note.entry))")
                    .font(.system(size: DriveLayout.text, weight: .semibold))
                    .lineLimit(1)
                Text(note.listLine(wording)).font(.system(size: 30, weight: .bold))
            }
            .lineLimit(2)
            .minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Controls

/// A row under the map, or a column at the side with the same three things in it.
private struct Controls: View {
    let isColumn: Bool

    @Environment(AppModel.self) private var model
    @State private var isStopping = false

    var body: some View {
        // Stop is at the outer end of a row and at the foot of a column, away from the clock.
        let stack = isColumn ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 8))
        stack {
            if isColumn {
                Spacer(minLength: 0)
                speed
                other
                stop
            } else {
                stop
                if !isStopping { speed }
                other
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isStopping) { _, new in new }
        .task(id: isStopping) {
            guard isStopping else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { isStopping = false }
        }
    }

    /// Asks first. "Keep going" is where Stop was, so that a double tap or a bump changes nothing.
    @ViewBuilder
    private var stop: some View {
        if isStopping {
            button { isStopping = false } label: { Text("Keep going") }
        } else {
            button { isStopping = true } label: {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.danger)
                    .stroke(.white, lineWidth: 2)
                    .frame(width: 22, height: 22)
                Text("Stop")
            }
            .accessibilityLabel("Stop")
        }
    }

    @ViewBuilder
    private var other: some View {
        if isStopping {
            button(.danger) { model.stopDrive() } label: { Text("End drive") }
        } else {
            button { model.preferences.sound.toggle() } label: {
                Image(systemName: model.preferences.sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .frame(height: 22)
                Text(model.preferences.sound ? "Voice" : "Muted")
            }
            .accessibilityLabel("Voice")
            .accessibilityValue(model.preferences.sound ? "On" : "Off")
        }
    }

    private var speed: some View {
        VStack(spacing: 0) {
            Text("\(Int((model.view.speed * 2.23694).rounded()))").font(.system(size: 30, weight: .bold)).monospacedDigit()
            Text(model.driving?.kind != .demo ? "mph" : isColumn ? "mph\ndemo" : "mph, demo")
                .font(.system(size: 15))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.driveSoft)
        }
        .frame(width: 78)
        .accessibilityElement(children: .combine)
    }

    private func button(
        _ color: Color = .driveButton, action: @escaping () -> Void, @ViewBuilder label: () -> some View
    ) -> some View {
        let stack = isColumn ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        return Button(action: action) {
            stack { label() }
                .font(.system(size: isColumn ? 17 : 20, weight: .bold))
                .multilineTextAlignment(.center)
                .lineLimit(isColumn ? 2 : 1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.white)
                .frame(maxWidth: isColumn ? 72 : .infinity, minHeight: 68, maxHeight: isColumn ? 84 : 68)
                .background(color, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
