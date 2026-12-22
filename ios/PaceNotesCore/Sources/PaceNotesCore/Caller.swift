import Foundation

// These describe an unhurried driver and exist only to time speech. They are
// not advice, and nothing derived from them may be shown or spoken as a speed.
private let reaction = 1.2 // seconds between hearing a note and acting on it
private let comfortableBraking = 3.0 // m/s²
private let comfortableLateral = 3.5 // m/s²
private let minTalkingSpeed = 2.0 // m/s; below this the car is parked or in a queue

private let maxChain = 3 // corners in one phrase
private let lookahead = 2 * maxChain // corners considered when deciding how early to start
private let linkWithin = 2.0 // seconds: a shorter silence is not worth breaking a phrase for
private let slack = 1.0 // seconds: start this early so that speeding up does not cost the full note
private let pause = 0.5 // seconds: gap between phrases, and time for a voice to report busy

public struct Call: Equatable, Sendable {
    public var text: String
    public var corners: [Corner]
}

/// Decides what to say and when. Each unmuted corner is called once or marked missed.
struct Caller {
    enum Status { case pending, called, missed }

    let wording: Wording
    let corners: [Corner]
    private var states: [Status]
    private var next = 0 // everything before this has been called or missed
    private var lastCall: Double? // time of the last phrase

    init(_ corners: [Corner], _ wording: Wording) {
        self.wording = wording
        self.corners = corners.filter { !$0.muted }
        states = self.corners.map { _ in .pending }
    }

    /// Muted corners stay pending: they are never called and never missed.
    func status(_ id: String) -> Status {
        corners.firstIndex { $0.id == id }.map { states[$0] } ?? .pending
    }

    /// Makes every corner that starts beyond `s` callable again.
    mutating func rewind(_ s: Double) {
        for (i, corner) in corners.enumerated() where corner.entry > s {
            states[i] = .pending
            next = min(next, i)
        }
    }

    mutating func step(s: Double, speed: Double, time: Double, busy: Bool) -> Call? {
        while next < corners.count && corners[next].entry <= s { settle(1, .missed) }
        let sinceCall = lastCall.map { time - $0 } ?? .infinity
        let justSpoke = sinceCall >= 0 && sinceCall < pause
        if busy || justSpoke || !(speed >= minTalkingSpeed) { return nil }

        while next < corners.count {
            let ahead = Array(corners[next...].prefix(lookahead))
            let chain = chainLength(ahead, s, speed)
            if s < startPoint(ahead, chain, speed) { return nil }

            if let call = bestFit(Array(ahead.prefix(chain)), s, speed) {
                settle(call.corners.count, .called)
                lastCall = time
                return call
            }
            settle(1, .missed) // too late even for the brief form
        }
        return nil
    }

    private mutating func settle(_ count: Int, _ status: Status) {
        for i in next..<(next + count) { states[i] = status }
        next += count
    }

    /// Metres covered while saying the corners' full notes.
    private func speechRoad(_ corners: [Corner], _ speed: Double) -> Double {
        speed * speechSeconds(phraseFor(corners, wording))
    }

    /// How many corners share this phrase because their own call would come
    /// before it ends, or so soon after that one phrase is easier to follow, or
    /// because one corner runs straight into the next.
    private func chainLength(_ ahead: [Corner], _ s: Double, _ speed: Double) -> Int {
        var count = 1
        for i in 1..<max(1, min(ahead.count, maxChain)) {
            let phraseEnd = max(
                readyPoint(ahead[0], speed),
                s + speechRoad(Array(ahead.prefix(count)), speed))
            let ownStart = readyPoint(ahead[i], speed) - speechRoad([ahead[i]], speed)
            let runsOn = count == i && ahead[i].entry - ahead[i - 1].exit <= into
            if runsOn || ownStart < phraseEnd + linkWithin * speed { count = i + 1 }
        }
        return count
    }

    /// Where to start talking. The phrase should end by the first corner's ready
    /// point; and since corners queue for one voice, each later corner needs
    /// everything up to and including its own note said by its ready point.
    private func startPoint(_ ahead: [Corner], _ chain: Int, _ speed: Double) -> Double {
        var start = readyPoint(ahead[0], speed) - speechRoad(Array(ahead.prefix(chain)), speed)
        for i in ahead.indices.dropFirst() {
            let gap = i < chain ? 0 : pause * speed
            let speech = speechRoad(Array(ahead.prefix(i + 1)), speed)
            start = min(start, readyPoint(ahead[i], speed) - speech - gap)
        }
        return start - slack * speed
    }

    /// The most useful phrase that still ends before the first corner: cover as
    /// many of the chained corners as possible, in full if there is time to react.
    private func bestFit(_ chain: [Corner], _ s: Double, _ speed: Double) -> Call? {
        for count in stride(from: chain.count, to: 0, by: -1) {
            let corners = Array(chain.prefix(count))
            for brief in [false, true] {
                let text = phraseFor(corners, wording, brief: brief)
                let end = s + speed * speechSeconds(text)
                let limit = corners[0].entry - (brief ? 0 : reaction * speed)
                if end <= limit { return Call(text: text, corners: corners) }
            }
        }
        return nil
    }
}

/// The last point by which a note must have been heard, to react and slow comfortably.
private func readyPoint(_ corner: Corner, _ speed: Double) -> Double {
    let cornering = comfortableLateral * corner.radius // speed squared
    let braking = max(0, speed * speed - cornering) / (2 * comfortableBraking)
    return corner.entry - reaction * speed - braking
}
