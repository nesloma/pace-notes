import Foundation
import PaceNotesCore

struct Preferences: Codable, Equatable {
    var wording = Wording.numeric
    var prefersWinding = true
    var sound = true
    var loop = LoopSize.medium
    var findsCrests = true
}

extension Preferences {
    /// Settings saved by another version may lack some of these; the rest still count.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        wording = (try? saved.decode(Wording.self, forKey: .wording)) ?? wording
        prefersWinding = (try? saved.decode(Bool.self, forKey: .prefersWinding)) ?? prefersWinding
        sound = (try? saved.decode(Bool.self, forKey: .sound)) ?? sound
        loop = (try? saved.decode(LoopSize.self, forKey: .loop)) ?? loop
        findsCrests = (try? saved.decode(Bool.self, forKey: .findsCrests)) ?? findsCrests
    }
}

/// What is kept between launches.
struct Store {
    private let defaults = UserDefaults.standard

    var preferences: Preferences {
        get { read("preferences") ?? Preferences() }
        nonmutating set { write(newValue, "preferences") }
    }

    var reviews: [Review] {
        get { read("reviews") ?? [] }
        nonmutating set { write(newValue, "reviews") }
    }

    private func read<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func write(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
