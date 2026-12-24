import AVFoundation

/// George's recordings: one sound file, and a list of where in it each clip is. Made by scripts/voice.
struct Clips {
    struct Spot: Decodable {
        var start, seconds: Double

        init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            (start, seconds) = (try pair.decode(Double.self), try pair.decode(Double.self))
        }
    }

    private static let fade = 48 // samples, 2 ms: packing smears the voice a little past the end of a clip

    private let sound = Bundle.main.url(forResource: "George", withExtension: "m4a")
    private let spots: [String: Spot]

    init() {
        let list = Bundle.main.url(forResource: "George", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        spots = list.flatMap { try? JSONDecoder().decode([String: Spot].self, from: $0) } ?? [:]
    }

    /// The clips that together say `text`, or nil if any of it was never recorded.
    func find(_ text: String) -> [Spot]? {
        var found: [Spot] = []
        for part in text.lowercased().replacingOccurrences(of: "'", with: "’").split(separator: ",") {
            var words = part.split(separator: " ")
            while !words.isEmpty {
                guard let (spot, count) = match(words) else { return nil }
                found.append(spot)
                words.removeFirst(count)
            }
        }
        return found
    }

    /// The clip for as many of the first words as there is one for, and how many those are.
    private func match(_ words: [Substring]) -> (Spot, Int)? {
        // "into" and "and" were cut from before the very word that follows, and that word is not used up.
        if ["into", "and"].contains(words[0]) {
            return spots[words.prefix(2).joined(separator: " ")].map { ($0, 1) }
        }
        for count in (1...words.count).reversed() {
            let key = words.prefix(count).joined(separator: " ")
            guard let closing = spots[key] else { continue }
            // A note that runs on into the next word has a take of its own, marked "+".
            return (count < words.count ? spots[key + "+"] ?? closing : closing, count)
        }
        return nil
    }

    /// The clips as one piece of sound, so that nothing can come between them.
    func read(_ spots: [Spot]) -> AVAudioPCMBuffer? {
        guard let sound = sound.flatMap({ try? AVAudioFile(forReading: $0) }) else { return nil }
        let format = sound.processingFormat
        let frames = spots.map { AVAudioFrameCount($0.seconds * format.sampleRate) }
        guard let whole = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames.reduce(0, +)),
              let to = whole.floatChannelData?[0] else { return nil }
        for (spot, count) in zip(spots, frames) {
            guard let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return nil }
            sound.framePosition = AVAudioFramePosition(spot.start * format.sampleRate)
            do { try sound.read(into: part, frameCount: count) } catch { return nil }
            guard let from = part.floatChannelData?[0] else { return nil }
            (to + Int(whole.frameLength)).update(from: from, count: Int(part.frameLength))
            whole.frameLength += part.frameLength
            let last = to + Int(whole.frameLength) - 1
            for i in 0..<min(Self.fade, Int(part.frameLength)) { last[-i] *= Float(i) / Float(Self.fade) }
        }
        return whole
    }
}
