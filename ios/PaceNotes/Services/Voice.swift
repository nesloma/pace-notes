import AVFoundation
import PaceNotesCore

/// The co-driver. Speaks one phrase at a time, over music. The drive engine decides what is worth saying.
///
/// George's recordings say it if they cover every word. If not, the phone's own voice says all of it, since a
/// change of voice in the middle of a phrase is one more thing to work out. Either way a phrase has a time limit:
/// a voice that sticks must not cost the driver every call after it.
@MainActor
final class Voice {
    private static let grace = 1.5 // seconds a phrase may take beyond half as long again as it should
    private static let slowStart = 2.5 // the same for the first one
    private static let hush = 1.2 // seconds of silence before music gets its volume back, so that it does not pump

    private let clips = Clips()
    private var speaker = Speaker()
    private var phrase = 0 // counts phrases, so that the end of an old one cannot end a new one

    private(set) var isBusy = false

    var isEnabled = true {
        didSet { if !isEnabled { stop() } }
    }

    /// Before a drive. The first words are slow to come, so they are these, not a note; and the driver hears
    /// that the voice works.
    func start() {
        if isEnabled { hear("notes ready", grace: Self.slowStart) }
        Task { await speaker.warmUp() }
    }

    /// Drops whatever is still being said.
    func say(_ text: String) {
        if isEnabled { hear(text) }
    }

    /// Even with the notes muted: for trying the voice while parked.
    func hear(_ text: String) { hear(text, grace: Self.grace) }

    /// Falls silent and gives music its volume back.
    func stop() {
        phrase += 1
        isBusy = false
        Task { await speaker.release() }
    }

    /// How long it takes to say: known for George, a guess for the phone's own voice.
    nonisolated func seconds(_ text: String) -> Double {
        clips.find(text)?.map(\.seconds).reduce(0, +) ?? speechSeconds(text)
    }

    private func hear(_ text: String, grace: Double) {
        phrase += 1
        let this = phrase
        isBusy = true
        Task {
            await speaker.say(text, clips) { Task { @MainActor in self.finished(this) } }
        }
        Task {
            try? await Task.sleep(for: .seconds(1.5 * seconds(text) + grace))
            if isBusy, this == phrase { restart() }
        }
    }

    private func finished(_ this: Int) {
        guard this == phrase else { return }
        isBusy = false
        Task {
            try? await Task.sleep(for: .seconds(Self.hush))
            if this == phrase { await speaker.release() }
        }
    }

    /// Something has stuck. Go on with a new speaker rather than wait for this one.
    private func restart() {
        phrase += 1
        let this = phrase
        isBusy = false
        let stuck = speaker
        speaker = Speaker()
        Task {
            await stuck.silence()
            if this == phrase { await speaker.release() }
        }
    }
}

/// Where the sound comes out. The phone can take a while to answer, or never do, so it is asked away from the
/// main thread, one thing at a time.
private actor Speaker {
    private let session = AVAudioSession.sharedInstance()
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private let reader = AVSpeechSynthesizer()
    private let listener = Listener()
    private lazy var readerVoice = Self.best() // looking through the voices takes a while

    /// The phone's own voice is slow the first time, so it says something unheard.
    func warmUp() {
        reader.write(utterance("one")) { _ in }
    }

    func say(_ text: String, _ clips: Clips, ended: @escaping @Sendable () -> Void) {
        silence()
        // Lowers music while a note is spoken; pauses podcasts, which would talk over it.
        try? session.setCategory(
            .playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        if let phrase = clips.find(text).flatMap(clips.read), start(phrase.format) {
            player.scheduleBuffer(phrase, completionCallbackType: .dataPlayedBack) { _ in ended() }
            player.play()
        } else {
            let utterance = utterance(text)
            utterance.ended = ended
            reader.delegate = listener
            reader.speak(utterance)
        }
    }

    func silence() {
        player.stop()
        reader.stopSpeaking(at: .immediate)
    }

    /// Gives music its volume back, which the phone refuses while a player is still running.
    func release() {
        silence()
        engine.pause()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func start(_ format: AVAudioFormat) -> Bool {
        // It stops by itself when the car's Bluetooth comes or goes.
        if engine.isRunning { return true }
        if player.engine == nil {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        if (try? engine.start()) != nil { return true }
        (engine, player) = (AVAudioEngine(), AVAudioPlayerNode()) // for the next phrase
        return false
    }

    private func utterance(_ text: String) -> Utterance {
        let utterance = Utterance(string: text)
        utterance.voice = readerVoice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.08
        return utterance
    }

    /// The notes are English, whatever the phone's language. British, like George, if there is a choice.
    private static func best() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice)
        }
        return voices.max { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: "en-GB")
    }

    private static func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
        voice.quality.rawValue * 10 + (voice.language == "en-GB" ? 2 : 0) + (voice.gender == .male ? 1 : 0)
    }
}

private final class Utterance: AVSpeechUtterance {
    var ended: () -> Void = {}
}

/// Hears when the phone's own voice comes to the end.
private final class Listener: NSObject, AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        (utterance as? Utterance)?.ended()
    }
}
