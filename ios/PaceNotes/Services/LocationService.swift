import CoreLocation
import PaceNotesCore

/// Seconds on the steady clock used for every fix and tick in a drive.
func now() -> Double { ProcessInfo.processInfo.systemUptime }

enum LocationProblem: LocalizedError {
    case denied, noSignal

    var errorDescription: String? {
        switch self {
        case .denied: "Pace Notes needs your location. Turn it on in Settings."
        case .noSignal: "Can't find where you are. Move to a clearer view of the sky and try again."
        }
    }
}

/// GPS fixes for a drive, and a single position for planning.
@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var onFix: ((Fix) -> Void)?
    private var onDenied: (() -> Void)?
    private var permissionWaiters: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// Where the car is now, good enough to plan from.
    func currentPlace() async throws -> CLLocationCoordinate2D {
        try await askPermission()
        return try await withThrowingTaskGroup(of: CLLocationCoordinate2D.self) { group in
            group.addTask {
                for try await update in CLLocationUpdate.liveUpdates() {
                    if let location = update.location, location.horizontalAccuracy >= 0,
                       location.horizontalAccuracy <= 100, abs(location.timestamp.timeIntervalSinceNow) < 15 {
                        return location.coordinate
                    }
                }
                throw LocationProblem.noSignal
            }
            group.addTask {
                try await Task.sleep(for: .seconds(15))
                throw LocationProblem.noSignal
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    /// Keeps going with the screen locked, until `stop`.
    func start(onFix: @escaping (Fix) -> Void, onDenied: @escaping () -> Void) async throws {
        try await askPermission()
        self.onFix = onFix
        self.onDenied = onDenied
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        onFix = nil
        onDenied = nil
    }

    private func askPermission() async throws {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { waiter in
                permissionWaiters.append(waiter)
                manager.requestWhenInUseAuthorization()
            }
        }
        guard isAllowed else { throw LocationProblem.denied }
    }

    private var isAllowed: Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
    }

    // The manager was created on the main thread, so it calls back there.

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard self.manager.authorizationStatus != .notDetermined else { return }
            permissionWaiters.forEach { $0.resume() }
            permissionWaiters = []
            if !isAllowed { onDenied?() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            for location in locations where location.horizontalAccuracy >= 0 {
                onFix?(Fix(location))
            }
        }
    }

    /// Core Location keeps trying after an error; the drive engine notices missing fixes itself.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension Fix {
    init(_ location: CLLocation) {
        self.init(
            point: Point(location.coordinate),
            accuracy: location.horizontalAccuracy,
            speed: location.speed >= 0 ? location.speed : nil,
            heading: location.course >= 0 ? location.course : nil,
            time: now() - max(0, -location.timestamp.timeIntervalSinceNow)
        )
    }
}

extension Point {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(longitude: coordinate.longitude, latitude: coordinate.latitude)
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
