import PaceNotesCore
import SwiftUI

/// Made to be read in under a second. Nothing on it moves about.
struct DriveScreen: View {
    let route: Route

    @Environment(AppModel.self) private var model
    @State private var isFollowing = true

    /// The system's appearance, which this always-dark screen would otherwise hide.
    private var isNight: Bool { UIScreen.main.traitCollection.userInterfaceStyle == .dark }

    var body: some View {
        GeometryReader { space in
            let insets = space.safeAreaInsets
            let size = CGSize(
                width: space.size.width + insets.leading + insets.trailing,
                height: space.size.height + insets.top + insets.bottom)
            Group {
                if size.width > size.height { landscape(size, insets) } else { portrait(size, insets) }
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
        }
        .background(Color.coal.ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .persistentSystemOverlays(.hidden)
        .onChange(of: model.view.status) { _, status in
            if let pause = Pause(status) {
                AccessibilityNotification.Announcement("\(pause.title). \(pause.detail)").post()
            }
        }
    }

    // MARK: Layout

    private func portrait(_ size: CGSize, _ insets: EdgeInsets) -> some View {
        let sign = min(0.54 * size.width, 0.28 * size.height, 230)
        let board = Board.Sizes(
            sign: sign, signRow: sign,
            band: min(98, max(72, 0.108 * size.height)), number: 0.78,
            after: min(84, max(64, 0.094 * size.height)),
            smallSign: size.width < 390 ? 46 : 52, leading: 0)
        return VStack(spacing: 0) {
            Group {
                if let pause { PauseBlock(pause: pause, symbol: 112, title: 56, insets: insets.topOnly) } else {
                    self.board(board).padding(.top, insets.top)
                }
            }
            .frame(height: insets.top + board.total)
            map
            Controls(isNarrow: false)
                .padding(8)
                .padding(.bottom, insets.bottom > 0 ? insets.bottom - 8 : 0)
                .overlay(alignment: .top) { Rectangle().fill(Color.driveLine).frame(height: 1) }
        }
    }

    private func landscape(_ size: CGSize, _ insets: EdgeInsets) -> some View {
        let width = 0.54 * size.width
        let (band, after) = (0.21 * size.height, 0.19 * size.height)
        let row = size.height - band - after - 8 - insets.bottom
        let board = Board.Sizes(
            sign: min(0.5 * (width - insets.leading), 0.52 * size.height, row), signRow: row,
            band: band, number: 0.8, after: after, smallSign: 46, leading: insets.leading)
        return HStack(spacing: 0) {
            Group {
                if let pause { PauseBlock(pause: pause, symbol: 88, title: 48, insets: insets) } else {
                    self.board(board).padding(.bottom, insets.bottom)
                }
            }
            .frame(width: width)
            Rectangle().fill(Color.driveLine).frame(width: 1)
            VStack(spacing: 0) {
                map
                Controls(isNarrow: size.width < 700)
                    .padding(8)
                    .padding(.trailing, insets.trailing)
                    .padding(.bottom, insets.bottom > 0 ? insets.bottom - 8 : 0)
            }
        }
    }

    // MARK: Parts

    private var pause: Pause? { Pause(model.view.status) }

    private func board(_ sizes: Board.Sizes) -> some View {
        Board(
            next: model.view.next, toFinish: route.path.length - model.view.s,
            wording: model.preferences.wording, isNight: isNight, sizes: sizes)
    }

    private var map: some View {
        let view = model.view
        return RouteMap(
            route: route,
            marked: view.next.map(\.id),
            follows: true,
            car: view.point.map {
                .init(point: $0, heading: view.heading ?? 0, speed: view.speed,
                      accuracy: model.accuracy, isSure: view.status == .on)
            },
            isFollowing: $isFollowing)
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

private extension EdgeInsets {
    var topOnly: EdgeInsets { EdgeInsets(top: top, leading: 0, bottom: 0, trailing: 0) }
}

// MARK: - The next corners

private struct Board: View {
    struct Sizes {
        var sign: CGFloat
        var signRow: CGFloat
        var band: CGFloat
        /// Height of the distance, as a share of the band.
        var number: CGFloat
        var after: CGFloat
        var smallSign: CGFloat
        var leading: CGFloat
        var total: CGFloat { signRow + band + 8 + after }
    }

    let next: [Drive.Upcoming]
    let toFinish: Double
    let wording: Wording
    let isNight: Bool
    let sizes: Sizes

    var body: some View {
        VStack(spacing: 0) {
            if let first = next.first {
                sign(first.corner)
                distance(first)
                countdown(first)
            } else {
                noMore
            }
            after
        }
        .lineLimit(1)
    }

    private func sign(_ corner: Corner) -> some View {
        let color = Color.grade(corner.tightGrade)
        return HStack(spacing: 0) {
            CornerSign(corner).frame(width: sizes.sign, height: sizes.sign)
            GeometryReader { rest in
                let width = rest.size.width
                Text(corner.mark)
                    .font(.system(size: markSize(corner, width), weight: .heavy))
                    .kerning(corner.shape != nil ? -0.02 * 0.24 * width : corner.mark.count > 1 ? -0.02 * width : 0)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.leading, sizes.leading)
        .frame(height: sizes.signRow)
        .foregroundStyle(isNight ? color : .coal)
        // Not behind the clock, which would be unreadable on a pale grade.
        .background(isNight ? Color.coal : color, ignoresSafeAreaEdges: [])
        .overlay { if isNight { Rectangle().strokeBorder(color, lineWidth: 4) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(corner.line(wording))
    }

    private func markSize(_ corner: Corner, _ width: CGFloat) -> CGFloat {
        if corner.shape != nil { return 0.24 * width }
        return corner.mark.count > 1 ? 0.5 * width : min(0.98 * sizes.sign, 1.15 * width)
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
            Text(upcoming.corner.rest(wording))
                .font(.system(size: 26, weight: .bold))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .padding(.leading, sizes.leading + 16)
        .padding(.trailing, 16)
        .frame(height: sizes.band)
        .accessibilityElement(children: .combine)
    }

    private func number(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.system(size: sizes.band * sizes.number, weight: .heavy)).monospacedDigit()
            Text(unit).font(.system(size: 24, weight: .semibold))
        }
        .fixedSize()
    }

    private func countdown(_ upcoming: Drive.Upcoming) -> some View {
        GeometryReader { bar in
            Color.grade(upcoming.corner.tightGrade)
                .frame(width: bar.size.width * min(1, upcoming.distance / 300))
                .animation(.linear(duration: 0.1), value: upcoming.distance)
                .id(upcoming.id) // a new corner starts afresh
        }
        .frame(height: 8)
        .background(Color.driveTrack)
        .accessibilityHidden(true)
    }

    private var noMore: some View {
        let (value, unit) = roadDistance(toFinish)
        return VStack(alignment: .leading, spacing: 4) {
            Text("No more corners").font(.system(size: 26, weight: .bold))
            number(value, "\(unit) to finish")
        }
        .padding(.leading, sizes.leading + 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: sizes.signRow + sizes.band + 8)
        .accessibilityElement(children: .combine)
    }

    private var after: some View {
        HStack(spacing: 0) {
            ForEach(1..<4) { i in
                if i > 1 { Rectangle().fill(Color.driveLine).frame(width: 1) }
                Group {
                    if i < next.count { cell(next[i - 1].corner, next[i].corner) } else { Color.clear }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.leading, sizes.leading)
        .frame(height: sizes.after)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.driveLine).frame(height: 1) }
    }

    private func cell(_ previous: Corner, _ corner: Corner) -> some View {
        let color = Color.grade(corner.tightGrade)
        return HStack(spacing: 8) {
            CornerSign(corner)
                .frame(width: sizes.smallSign, height: sizes.smallSign)
                .foregroundStyle(isNight ? color : .coal)
                .background(isNight ? Color.coal : color)
                .overlay { if isNight { Rectangle().strokeBorder(color, lineWidth: 2) } }
            VStack(alignment: .leading, spacing: 0) {
                Text(linkText(from: previous, to: corner)).font(.system(size: 16))
                Text(corner.numberMark).font(.system(size: 32, weight: .heavy)).foregroundStyle(color)
            }
            .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Then \(corner.line(wording))")
    }
}

// MARK: - When notes are paused

private struct Pause {
    enum Symbol { case target, system(String) }

    var symbol = Symbol.target
    var title: String
    var detail: String
    var background = Color.coal
    var ink = Color.white

    init?(_ status: Drive.Status) {
        switch status {
        case .on:
            return nil
        case .waiting:
            (title, detail) = ("Waiting for GPS", "Notes start once your position is known.")
        case .locating:
            (title, detail) = ("Finding your place", "Notes start once it’s clear where you are on the route.")
        case .weakGPS:
            (title, detail) = ("Weak GPS", "Notes are paused until the signal improves.")
        case .off:
            (title, detail) = ("Off route", "Notes are paused. Rejoin the line on the map.")
            (symbol, background, ink) = (.system("arrow.triangle.branch"), .signal, .coal)
        case .wrongWay:
            (title, detail) = ("Wrong way", "Notes are paused. You’re going back along the route.")
            (symbol, background) = (.system("arrow.uturn.down"), .danger)
        case .finished:
            (title, detail) = ("Finish", "End of the route.")
            symbol = .system("flag.checkered")
        }
    }
}

private struct PauseBlock: View {
    let pause: Pause
    let symbol: CGFloat
    let title: CGFloat
    let insets: EdgeInsets

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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
            Text(pause.title).font(.system(size: title, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
            Text(pause.detail).font(.title2).dynamicTypeSize(...DynamicTypeSize.accessibility1).minimumScaleFactor(0.7)
        }
        .padding(24)
        .padding(insets)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(pause.ink)
        .background(pause.background)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Controls

private struct Controls: View {
    /// Room for symbols only.
    let isNarrow: Bool

    @Environment(AppModel.self) private var model
    @State private var isStopping = false

    var body: some View {
        HStack(spacing: 8) {
            if isStopping {
                // Where Stop was, so that a double tap changes nothing.
                button { isStopping = false } label: { Text("Keep going") }
                button(.danger) { model.stopDrive() } label: { Text("End drive") }
            } else {
                button { isStopping = true } label: {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.danger)
                        .stroke(.white, lineWidth: 2)
                        .frame(width: 20, height: 20)
                    if !isNarrow { Text("Stop") }
                }
                .accessibilityLabel("Stop")
                speed
                button { model.preferences.sound.toggle() } label: {
                    Image(systemName: model.preferences.sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    if !isNarrow { Text(model.preferences.sound ? "Voice" : "Muted") }
                }
                .accessibilityLabel("Voice")
                .accessibilityValue(model.preferences.sound ? "On" : "Off")
            }
        }
        .frame(height: 68)
        .sensoryFeedback(.impact(weight: .light), trigger: isStopping) { _, new in new }
        .task(id: isStopping) {
            guard isStopping else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { isStopping = false }
        }
    }

    private var speed: some View {
        VStack(spacing: 0) {
            Text("\(Int((model.view.speed * 2.23694).rounded()))").font(.system(size: 28, weight: .bold)).monospacedDigit()
            Text(model.driving?.kind == .demo ? "mph, demo" : "mph")
                .font(.system(size: 14))
                .foregroundStyle(Color.driveSoft)
        }
        .lineLimit(1)
        .frame(width: 78)
        .accessibilityElement(children: .combine)
    }

    private func button(
        _ color: Color = .driveButton, action: @escaping () -> Void, @ViewBuilder label: () -> some View
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) { label() }
                .font(.system(size: 20, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(color, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}
