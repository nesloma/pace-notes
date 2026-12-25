import PaceNotesCore
import SwiftUI

/// The Lock Screen's picture of a drive, and that of the Dynamic Island held open, which is lower.
struct LiveBoard: View {
    let state: LiveDrive.ContentState
    let isStale: Bool
    var isLow = false

    var body: some View {
        if let message = state.message(isStale) {
            MessageRow(message: message, size: 56).padding(isLow ? 0 : 16)
        } else if let next = state.next {
            VStack(spacing: isLow ? 6 : 12) {
                HStack(spacing: 14) {
                    LiveSign(item: next, size: isLow ? 64 : 84)
                    VStack(alignment: .leading, spacing: -2) {
                        NoteWords(item: next, size: isLow ? 30 : 40)
                        Text(state.distance).font(.system(size: isLow ? 28 : 36, weight: .heavy)).monospacedDigit()
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                    if let after = state.after { After(item: after, link: state.link, size: isLow ? 36 : 44) }
                }
                CountdownBar(countdown: state.countdown, color: next.look.nightInk)
                    .padding(.horizontal, isLow ? 8 : 0) // clear of the island's round corners
            }
            .padding(isLow ? 0 : 16)
            .foregroundStyle(.white)
        } else {
            NoMore(distance: state.distance).padding(isLow ? 0 : 16)
        }
    }
}

/// CarPlay's Dashboard and a watch: room for one glance.
struct LiveGlance: View {
    let state: LiveDrive.ContentState
    let isStale: Bool

    var body: some View {
        Group {
            if let message = state.message(isStale) {
                MessageRow(message: message, size: 40)
            } else if let next = state.next {
                ViewThatFits(in: .horizontal) {
                    row(next, state.after)
                    row(next, nil)
                }
            } else {
                NoMore(distance: state.distance)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white)
    }

    private func row(_ next: LiveDrive.Item, _ after: LiveDrive.Item?) -> some View {
        HStack(spacing: 10) {
            LiveSign(item: next, size: 60)
            VStack(alignment: .leading, spacing: -2) {
                Text(next.shortMark).font(.system(size: 28, weight: .heavy)).foregroundStyle(next.look.nightInk)
                Text(state.distance).font(.system(size: 24, weight: .heavy)).monospacedDigit()
            }
            .fixedSize()
            Spacer(minLength: after == nil ? 0 : 6)
            if let after { After(item: after, link: state.link, size: 34) }
        }
    }
}

/// The next corner in the Dynamic Island: its arrow, and its number or word.
struct LiveMark: View {
    let state: LiveDrive.ContentState
    let isStale: Bool
    var hasText = true

    var body: some View {
        if let message = state.message(isStale) {
            Image(systemName: message.symbol).foregroundStyle(message.tone == .plain ? .white : message.tone.background)
        } else if let next = state.next {
            // The island of a closed Duo is upright, and has no room for the number beside the arrow.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) { parts(next, sign: 24, text: 17) }
                VStack(spacing: -4) { parts(next, sign: 20, text: 14) }
            }
            .foregroundStyle(next.look.nightInk)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(next.line)
        } else {
            Image(systemName: "flag.checkered")
        }
    }

    @ViewBuilder private func parts(_ next: LiveDrive.Item, sign: CGFloat, text: CGFloat) -> some View {
        if next.isFinish { Image(systemName: "flag.checkered") } else {
            CornerSign(next.sign).frame(width: sign, height: sign)
        }
        if hasText, next.grade != nil {
            Text(next.shortMark).font(.system(size: text, weight: .heavy)).lineLimit(1).fixedSize()
        }
    }
}

struct LiveDistance: View {
    let state: LiveDrive.ContentState
    let isStale: Bool

    var body: some View {
        if state.message(isStale) == nil {
            ViewThatFits(in: .horizontal) {
                Text(state.distance).fixedSize()
                // The number over its unit.
                VStack(spacing: -3) {
                    ForEach(state.distance.split(separator: " "), id: \.self) { Text($0).fixedSize() }
                }
                .font(.system(size: 15))
            }
            .fontWeight(.heavy).monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.distance)
        }
    }
}

/// A corner on its colour. Dark when the screen is dimmed, like the drive screen at night.
struct LiveSign: View {
    let item: LiveDrive.Item
    let size: CGFloat
    @Environment(\.isLuminanceReduced) private var isDim

    var body: some View {
        SignTile(look: item.look, isNight: isDim)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size / 9))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.line)
    }
}

/// The mark in its colour, then the rest of the note. Of a turn, the road: the arrow says which way it goes.
struct NoteWords: View {
    let item: LiveDrive.Item
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if item.grade != nil {
                Text(item.mark).font(.system(size: size, weight: .heavy)).foregroundStyle(item.look.nightInk).layoutPriority(1)
                if !item.rest.isEmpty { Text(item.rest) }
            } else {
                Text(item.rest.isEmpty ? item.mark : item.rest).lineLimit(2)
            }
            if item.hasCrest { CrestMark().frame(width: 24, height: 15) }
        }
        .font(.system(size: size / 2, weight: .bold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityHidden(true) // the sign says it
    }
}

/// The corner after the next.
struct After: View {
    let item: LiveDrive.Item
    let link: String
    let size: CGFloat

    var body: some View {
        VStack(spacing: 2) {
            Text(link).font(.system(size: 15, weight: .semibold)).monospacedDigit()
            HStack(spacing: 4) {
                LiveSign(item: item, size: size)
                if item.grade != nil {
                    Text(item.shortMark).font(.system(size: 0.6 * size, weight: .heavy)).foregroundStyle(item.look.nightInk)
                }
            }
        }
        .fixedSize()
    }
}

struct CountdownBar: View {
    let countdown: LiveDrive.Countdown
    let color: Color

    var body: some View {
        Group {
            switch countdown {
            case .still(let part): ProgressView(value: min(1, max(0, part)))
            case .running(let full, let empty):
                ProgressView(timerInterval: full...max(full, empty), countsDown: true) {} currentValueLabel: {}
            }
        }
        .progressViewStyle(.linear)
        .tint(color)
        .accessibilityHidden(true)
    }
}

private struct MessageRow: View {
    let message: LiveDrive.Message
    let size: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: message.symbol)
                .font(.system(size: size / 2, weight: .bold))
                .frame(width: size, height: size)
                .foregroundStyle(message.tone.ink)
                .background(message.tone == .plain ? Color.driveButton : message.tone.background, in: .rect(cornerRadius: size / 9))
                .accessibilityHidden(true)
            Text(message.title)
                .font(.system(size: 24, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7)
                .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
    }
}

private struct NoMore: View {
    let distance: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "flag.checkered").font(.system(size: 28, weight: .bold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    Text("No more corners")
                    Text("No corners")
                }
                .font(.system(size: 20, weight: .bold))
                Text("\(distance) to finish").font(.system(size: 20, weight: .semibold)).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
    }
}

extension LiveDrive.ContentState {
    /// What to say in place of a corner. An old picture could show one that is long past, so it shows none.
    func message(_ isStale: Bool) -> LiveDrive.Message? {
        isStale ? .init(title: "Open Pace Notes", symbol: "iphone", tone: .plain) : pause
    }
}

extension LiveDrive.Item {
    /// To be read out.
    var line: String {
        let side = grade == nil ? "" : sign.isLeft ? "Left " : "Right "
        return side + mark + (rest.isEmpty ? "" : ", \(rest)") + (hasCrest ? ", crest" : "")
    }
}
