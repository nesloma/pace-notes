import MapKit
import Observation

/// Suggestions while typing.
@MainActor @Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var matches: [MKLocalSearchCompletion] = []
    private(set) var foundNothing = false

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ text: String) {
        foundNothing = false
        if text.isEmpty { matches = [] }
        completer.queryFragment = text
    }

    // The completer was created on the main thread, so it calls back there.

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            matches = self.completer.results
            foundNothing = matches.isEmpty && !self.completer.queryFragment.isEmpty
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { matches = [] }
    }
}
