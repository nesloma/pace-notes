import Foundation

private let reaction = 1.2 // seconds between hearing a note and acting on it
private let settle = 1.0 // seconds before a corner by which to be ready even if there is no slowing to do
private let slack = 0.25 // seconds: start this early, as no prediction is exact...
private let slackIfNext = 2.0 // ...and this early if no other corner comes first
private let linkWithin = 1.0 // seconds: a shorter silence than this is not worth breaking a phrase for
private let turningIn = 1.0 // seconds from the start of a corner in which to hear of another is confusing
private let pause = 0.5 // seconds: gap between phrases, and time for a voice to report busy
private let tooSoon = 7.0 // seconds before a corner at which its note need not come yet
private let fades = 9.0 // seconds after which a note is worth hearing again; twice as many after each time
private let atTheStart = 110.0 // metres; a corner this near cannot wait until the car's place is known
private let minTalkingSpeed = 2.0 // m/s; below this the car is parked or in a queue
private let stuckAfter = 2.0 // seconds that a voice may be busy beyond twice the time its phrase takes

private let warnWithin = 25.0 // seconds before a turn from which to give early word of it...
private let warnBefore = 125.0 // ...metres before it, nearer than which its own call is early enough...
private let quiet = 4.0 // ...and seconds of silence that must be left before the next phrase

private let tight = 3 // the gentlest grade that counts as tight

private let maxChain = 3 // corners in one phrase
private let lookahead = 2 * maxChain // notes considered when deciding how early to start

public struct Call: Equatable, Sendable {
    public var text: String
    /// Never a crest or a turn, so it is empty for one of those on its own.
    public var corners: [Corner]
}

/// Decides what to say and when. Each unmuted corner is called once or marked
/// missed. One that needs slowing down for is called again if its note has faded.
/// A turn is called like a corner, and where there is time for it early word of it
/// is given as well.
struct Caller {
    enum Status { case pending, called, missed }

    let wording: Wording
    let seconds: (String) -> Double
    let notes: [any Note]
    var pace: Pace
    private var states: [Status]
    private var heard: [String: (end: Double, times: Int)] = [:] // when a note was last over, how often said
    private var warned: Set<String> = [] // ids of turns of which early word was given
    private var next = 0 // everything before this is behind the car
    private var lastCall: Double? // time of the last phrase
    private var patience: Double? // time from which a voice that is still busy must be stuck

    /// `notes` are corners, crests and turns in the order of the road (see joinCrests and
    /// joinTurns). `corners` are all the car slows for, those that are junctions too.
    /// `seconds` tells how long the voice takes to say a text.
    init(
        _ notes: [any Note], _ wording: Wording, corners: [Corner]? = nil,
        seconds: @escaping (String) -> Double = speechSeconds
    ) {
        self.wording = wording
        self.seconds = seconds
        pace = Pace(corners ?? notes.compactMap { $0 as? Corner })
        self.notes = notes.filter { !$0.muted }
        states = self.notes.map { _ in .pending }
    }

    /// How many different corners have been called.
    var called: Int { notes.filter { $0 is Corner && heard[$0.id] != nil }.count }

    /// Muted corners stay pending: they are never called and never missed.
    func status(_ id: String) -> Status {
        notes.firstIndex { $0.id == id }.map { states[$0] } ?? .pending
    }

    /// Makes every corner that starts beyond `s` callable again, unless the driver has only just heard it.
    mutating func rewind(_ s: Double, _ time: Double) {
        for (i, note) in notes.enumerated() where note.entry > s && !isFresh(note, time) {
            states[i] = .pending
            warned.remove(note.id)
        }
    }

    /// Corners passed before the car could be placed on the route: said once, before it sets off.
    mutating func open(time: Double, busy: Bool) -> Call? {
        let near = Array(notes.filter { $0.entry < atTheStart }.prefix(maxChain))
        if isSpeaking(busy, time) || next > 0 || near.isEmpty || states[0] != .pending { return nil }
        return call(near, phraseFor(near, wording), time)
    }

    mutating func step(s: Double, speed: Double, time: Double, busy: Bool) -> Call? {
        moveTo(s)
        if isSpeaking(busy, time) || !(speed >= minTalkingSpeed) { return nil }

        let front = pace.slowingFor(s, speed)
        var ahead = unsaid(s, speed, time)
        while !ahead.isEmpty {
            let chain = chainLength(ahead)
            let startIn = startIn(ahead, chain)
            if startIn > slack(ahead, chain) { return warn(ahead, startIn, s, time) }
            if wouldMislead(ahead.prefix(chain), front) { return nil }

            if let fit = bestFit(ahead.prefix(chain)) { return call(fit.notes, fit.text, time) }
            // Too late even for the brief form.
            let i = index(ahead.removeFirst().note)
            if states[i] == .pending { states[i] = .missed }
        }
        return nil
    }

    /// The car may turn out not to have come as far as it was thought to be.
    private mutating func moveTo(_ s: Double) {
        while next > 0 && notes[next - 1].entry > s {
            next -= 1
            if states[next] == .missed { states[next] = .pending }
        }
        while next < notes.count && notes[next].entry <= s {
            if states[next] == .pending { states[next] = .missed }
            next += 1
        }
    }

    /// Whether to keep quiet for the last phrase. A voice still busy long after it is stuck, and is not waited for.
    private mutating func isSpeaking(_ busy: Bool, _ time: Double) -> Bool {
        let patience = patience ?? time + 2 * stuckAfter // it may be saying that the notes are ready
        self.patience = patience
        let sinceCall = lastCall.map { time - $0 } ?? .infinity
        return (busy && time < patience) || (sinceCall >= 0 && sinceCall < pause)
    }

    /// `notes` are what the phrase covers, which may be more than it has time to mention.
    private mutating func call(_ notes: [any Note], _ text: String, _ time: Double) -> Call {
        let seconds = seconds(text)
        for note in notes {
            states[index(note)] = .called
            heard[note.id] = (time + seconds, (heard[note.id]?.times ?? 0) + 1)
        }
        lastCall = time
        patience = time + 2 * seconds + stuckAfter
        return Call(text: text, corners: notes.compactMap { $0 as? Corner })
    }

    /// Early word of the next turn, if it is some way off and nothing else has to be said for `room` seconds.
    private mutating func warn(_ ahead: [Pace.Ahead], _ room: Double, _ s: Double, _ time: Double) -> Call? {
        guard let turn = notes[next...].first(where: { $0.kind == .turn }) as? Turn,
              let place = ahead.first(where: { $0.note.id == turn.id }),
              turn.way != .finish, !warned.contains(turn.id), heard[turn.id] == nil else { return nil }
        let metres = turn.entry - s
        if place.entry > warnWithin || metres < warnBefore { return nil }
        let text = warningFor(turn, metres)
        if seconds(text) + quiet > room { return nil }
        warned.insert(turn.id)
        return call([], text, time)
    }

    private func index(_ note: any Note) -> Int { notes.firstIndex { $0.id == note.id }! }

    /// The next notes with something to say.
    private func unsaid(_ s: Double, _ speed: Double, _ time: Double) -> [Pace.Ahead] {
        pace.ahead(Array(notes[next...].prefix(lookahead)), s, speed).filter { place in
            let state = states[index(place.note)]
            return state == .pending || (state == .called && hasFaded(place, time))
        }
    }

    /// Heard long before it is needed, with slowing to come and time to say it again first.
    private func hasFaded(_ place: Pace.Ahead, _ time: Double) -> Bool {
        if isCrest(place.note) || place.entry - place.slowing < 1 || place.slowing < speech([place]) { return false }
        return !isFresh(place.note, time + place.ready)
    }

    /// Whether its last call still counts: for longer after each, or in a queue one corner would sound like several.
    private func isFresh(_ note: any Note, _ time: Double) -> Bool {
        guard let last = heard[note.id] else { return false }
        return time - last.end <= fades * pow(2, Double(last.times - 1))
    }

    /// Seconds to say these full notes in one phrase.
    private func speech(_ ahead: some Sequence<Pace.Ahead>) -> Double {
        seconds(phraseFor(ahead.map(\.note), wording))
    }

    /// How many notes share this phrase: those whose own call would have to
    /// start before it ends, or so soon after that one phrase is easier to
    /// follow. And those that the road runs straight into, or that a crest in the
    /// corner before hides, if theirs would have to start before the car has
    /// turned into that corner.
    private func chainLength(_ ahead: [Pace.Ahead]) -> Int {
        var count = 1
        var corners = isCrest(ahead[0].note) ? 0 : 1
        while count < ahead.count && corners < maxChain {
            let (previous, next) = (ahead[count - 1], ahead[count])
            let end = max(ahead[0].ready, speech(ahead.prefix(count)))
            let start = next.ready - speech([next])
            let runsOn = next.note.entry - previous.note.exit <= into
            let isHidden = hasCrest(previous.note) && next.note.crest == previous.note.crest
            if start > end + linkWithin && !((runsOn || isHidden) && start < previous.entry + turningIn) { break }
            count += 1
            if !isCrest(next.note) { corners += 1 }
        }
        return count
    }

    /// Seconds until this phrase must start. Notes queue for one voice, so each
    /// later one needs everything up to and including itself said by the time it
    /// must be ready.
    private func startIn(_ ahead: [Pace.Ahead], _ chain: Int) -> Double {
        let starts = ahead.enumerated().map { i, place in
            place.ready - speech(ahead.prefix(max(chain, i + 1))) - (i < chain ? 0 : pause)
        }
        return starts.min()!
    }

    /// Seconds this phrase may start before it must. More if the car has already
    /// reached the corner in front, as long as nothing in it would come too soon.
    private func slack(_ ahead: [Pace.Ahead], _ chain: Int) -> Double {
        let isNext = ahead[0].note.id == notes[next].id
        let lead = ahead[chain - 1].entry - speech(ahead.prefix(chain))
        return isNext && lead < tooSoon ? slackIfNext : PaceNotesCore.slack
    }

    /// Whether a driver slowing for the corner in front would take a tight one, or a turn, in this phrase for that.
    private func wouldMislead(_ chain: ArraySlice<Pace.Ahead>, _ front: Corner?) -> Bool {
        guard let front, chain[0].note.id != front.id else { return false }
        if (chain[0].note as? Turn)?.corners.contains(front.id) == true { return false }
        return chain.contains { place in
            let isTight = ((place.note as? Corner)?.tightGrade ?? .max) <= tight
            return (isTight || place.note.kind == .turn) && place.note.entry - front.exit > into
        }
    }

    /// The most useful phrase that still ends before the first corner: cover as
    /// many of the chained notes as possible, in full if there is time to react.
    /// In brief there is no time for crests.
    private func bestFit(_ chain: ArraySlice<Pace.Ahead>) -> (text: String, notes: [any Note])? {
        for count in stride(from: chain.count, to: 0, by: -1) {
            let covered = Array(chain.prefix(count))
            let corners = covered.filter { !isCrest($0.note) }
            for brief in corners.isEmpty ? [false] : [false, true] {
                let said = brief ? corners : covered
                let text = phraseFor(said.map(\.note), wording, brief: brief)
                if seconds(text) <= said[0].entry - (brief ? 0 : reaction) { return (text, covered.map(\.note)) }
            }
        }
        return nil
    }
}

private func isCrest(_ note: any Note) -> Bool { note.kind == .crest }

private extension Pace.Ahead {
    /// The seconds until its note must have been said.
    var ready: Double { min(slowing, seen - settle) - reaction }
}
