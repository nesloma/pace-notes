import MapKit
import Observation

/// Suggestions while typing.
@MainActor @Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var matches: [MKLocalSearchCompletion] = []
    /// Why there are none.
    private(set) var issue: PlanIssue?

    /// Called when either changes.
    @ObservationIgnored var onChange: () -> Void = {}

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ text: String) {
        issue = nil
        if text.isEmpty { matches = [] }
        completer.queryFragment = text
    }

    // The completer was created on the main thread, so it calls back there.

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            matches = self.completer.results
            issue = matches.isEmpty && !self.completer.queryFragment.isEmpty ? .noPlaces : nil
            onChange()
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        let issue = explain(error, notFound: .noPlaces) as? PlanIssue
        MainActor.assumeIsolated {
            guard let issue else { return } // newer text took its place
            matches = []
            self.issue = issue
            onChange()
        }
    }
}
