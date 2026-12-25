import ActivityKit
import PaceNotesCore
import SwiftUI

/// Keeps the Lock Screen, the Dynamic Island and CarPlay's Dashboard up to date during a drive. Nothing in a drive
/// waits for it or depends on it: people can turn it off, and the phone may be slow to show what it is sent.
@MainActor
final class LiveDisplay {
    private static let pace = 1.0 // seconds between two updates about the same corner
    private static let heartbeat = 10.0 // seconds until one is sent even if nothing changed
    private static let life = 25.0 // seconds until what is shown is too old to be of use

    private var activity: Activity<LiveDrive>?
    private var shown = LiveDrive.ContentState()
    private var sent = 0.0
    private var sending: Task<Void, Never>?

    /// A drive that the phone cut short may have left one behind.
    init() { end() }

    /// Only works while the app is in front of someone, which it is when they start a drive.
    func start(_ state: LiveDrive.ContentState, at time: Double) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        (shown, sent) = (state, time)
        activity = try? Activity.request(attributes: LiveDrive(), content: content(state))
    }

    /// Call it as often as you like.
    func show(_ state: LiveDrive.ContentState, at time: Double) {
        guard let activity else { return }
        let isNews = state.next?.id != shown.next?.id || state.pause != shown.pause
        guard isNews || time - sent >= (state.looksLike(shown) ? Self.heartbeat : Self.pace) else { return }
        (shown, sent) = (state, time)
        // One after the other, so that an old one never lands on top of a new one.
        sending = Task { [sending, content = content(state)] in
            await sending?.value
            await activity.update(content)
        }
    }

    /// Takes it away.
    func end() {
        activity = nil
        let old = Activity<LiveDrive>.activities
        Task { [sending] in
            await sending?.value
            for activity in old { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func content(_ state: LiveDrive.ContentState) -> ActivityContent<LiveDrive.ContentState> {
        ActivityContent(state: state, staleDate: .now + Self.life, relevanceScore: 100)
    }
}

extension LiveDrive.ContentState {
    init(_ view: Drive.View, on route: Route, _ pause: Pause?) {
        self.pause = pause.map(LiveDrive.Message.init)
        distance = roadText(max(0, route.path.length - view.s))
        guard pause == nil, let first = view.next.first else { return }
        next = LiveDrive.Item(first, on: route.path)
        distance = first.distance < 5 ? "Now" : roadText(first.distance)
        // At walking pace a guess at when the car gets there is worth nothing.
        if view.speed > 2 {
            let empty = Date.now + first.distance / view.speed
            countdown = .running(empty - 300 / view.speed, empty)
        } else {
            countdown = .still(first.distance / 300)
        }
        guard view.next.count > 1 else { return }
        after = LiveDrive.Item(view.next[1], on: route.path)
        link = linkText(from: first.note, to: view.next[1].note)
    }

    /// The same but for a bar that ends within a second of the other's.
    func looksLike(_ other: Self) -> Bool {
        var other = other
        if case .running(_, let a) = countdown, case .running(_, let b) = other.countdown, abs(a.timeIntervalSince(b)) < 1 {
            other.countdown = countdown
        }
        return self == other
    }
}

private extension LiveDrive.Item {
    init?(_ upcoming: Drive.Upcoming, on path: PaceNotesCore.Path) {
        guard let look = SignLook(upcoming.note, on: path) else { return nil }
        self.init(
            id: upcoming.id, sign: look.sign, grade: upcoming.corner?.tightGrade, isFinish: look.isFinish,
            mark: upcoming.corner?.mark ?? upcoming.turn?.mark ?? "",
            shortMark: upcoming.corner?.numberMark ?? upcoming.turn?.shortMark ?? "",
            rest: upcoming.rest, hasCrest: upcoming.crestWords != nil)
    }
}

private extension LiveDrive.Message {
    init(_ pause: Pause) {
        let symbol = if case .system(let name) = pause.symbol { name } else { "location.fill" }
        self.init(title: pause.title, symbol: symbol, tone: pause.tone)
    }
}
