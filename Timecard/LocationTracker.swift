import CoreLocation
import TimecardKit

/// Records the device's location in the background, one sample per user-chosen
/// interval, into ``LocationLog`` (`Timecard-Locations.csv` in Documents).
///
/// Continuous location updates (the `location` background mode, never paused)
/// are what keep the app running while backgrounded; ``LocationSampler`` then
/// throttles the stream down to the polling frequency picked in Settings. With
/// "Always" permission, significant-change monitoring is also on as a backstop:
/// if the system terminates the app, the next significant move relaunches it in
/// the background, and `TimecardApp` calls ``start()`` again.
///
/// Settings (on/off, interval) are device preferences, not timecard data, so
/// they live in `UserDefaults` rather than in the store.
final class LocationTracker: NSObject, ObservableObject {
    static let shared = LocationTracker()

    private enum Key {
        static let isEnabled = "locationTrackingEnabled"
        static let interval = "locationSampleInterval"
    }

    /// Whether tracking is on. On by default; turning it off stops the hardware.
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Key.isEnabled)
            apply()
        }
    }

    /// Minimum seconds between recorded samples (one of
    /// ``LocationSampler/intervalOptions``).
    @Published var interval: TimeInterval {
        didSet {
            UserDefaults.standard.set(interval, forKey: Key.interval)
            sampler.interval = interval
        }
    }

    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    /// The most recent sample written this session, for display in Settings.
    @Published private(set) var lastSample: LocationSample?
    /// Why the most recent location couldn't be written to the log, or `nil`
    /// once one has been written again. Shown in Settings; tracking carries on.
    @Published private(set) var lastWriteError: String?
    let log = LocationLog.documentsLog()
    private let manager = CLLocationManager()
    private var sampler: LocationSampler

    private override init() {
        let defaults = UserDefaults.standard
        isEnabled = defaults.object(forKey: Key.isEnabled) as? Bool ?? true
        let storedInterval = defaults.double(forKey: Key.interval)
        let initialInterval = storedInterval > 0 ? storedInterval : LocationSampler.defaultInterval
        interval = initialInterval
        sampler = LocationSampler(interval: initialInterval)
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .other
    }

    /// Begins tracking if enabled (asking for permission the first time). Safe to
    /// call repeatedly. Inert under UI tests so no permission alert interrupts them.
    func start() {
        apply()
    }

    /// Brings the location hardware in line with ``isEnabled`` and the current
    /// authorization.
    private func apply() {
        guard !UITestSupport.isRunning else { return }
        guard isEnabled else {
            manager.stopUpdatingLocation()
            manager.stopMonitoringSignificantLocationChanges()
            return
        }
        switch authorizationStatus {
        case .notDetermined:
            // Starts in `locationManagerDidChangeAuthorization` once answered.
            manager.requestAlwaysAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
            if authorizationStatus == .authorizedAlways {
                manager.startMonitoringSignificantLocationChanges()
            }
        default:
            // Denied or restricted: Settings explains how to grant access.
            break
        }
    }

    private func record(_ location: CLLocation) {
        // A negative accuracy marks an invalid fix.
        guard location.horizontalAccuracy >= 0,
              sampler.shouldRecord(at: location.timestamp) else { return }
        let sample = LocationSample(
            time: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        do {
            try log.append(sample)
            lastSample = sample
            lastWriteError = nil
        } catch {
            // A failed write must not stop tracking, but it is not kept quiet.
            lastWriteError = error.localizedDescription
        }
    }
}

extension LocationTracker: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        apply()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        locations.forEach(record)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient (e.g. no fix yet); Core Location keeps trying on its own.
    }
}
