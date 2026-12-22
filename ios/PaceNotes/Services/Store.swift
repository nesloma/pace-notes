import Foundation
import PaceNotesCore

struct Preferences: Codable, Equatable {
    enum Units: String, Codable, CaseIterable { case miles, kilometres }

    var wording = Wording.numeric
    var prefersWinding = true
    var sound = true
    var units: Units = Locale.current.measurementSystem == .metric ? .kilometres : .miles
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
