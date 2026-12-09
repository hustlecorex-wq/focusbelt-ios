import CoreLocation
import Foundation

/// Knows whether the phone is at home, for the WhatsApp lock (home only). Two sources, both of
/// which wake the app even when it is closed: a geofence around home (enter / leave) and
/// significant location changes (moves of about 500 m). Each event writes the place to the Vault and
/// re-runs the WhatsApp lock, so leaving home takes it down and coming back puts it up again.
/// Same design as Morning Focus.
final class HomeWatch: NSObject, CLLocationManagerDelegate {
    static let shared = HomeWatch()

    private let manager = CLLocationManager()
    private var waiters: [(CLLocation?) -> Void] = []
    private var booted = false

    /// Called on the main thread after anything changes.
    var onChange: (() -> Void)?

    var authorization: CLAuthorizationStatus { manager.authorizationStatus }
    var precise: Bool { manager.accuracyAuthorization == .fullAccuracy }

    /// Called at launch, before anything else, so a location event that relaunched the app in the
    /// background reaches the delegate.
    func boot() {
        guard !booted else { return }
        booted = true
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        refreshMonitoring()
    }

    func requestWhenInUse() { manager.requestWhenInUseAuthorization() }
    func requestAlways() { manager.requestAlwaysAuthorization() }

    /// One fresh fix. `done` gets nil when location fails.
    func requestFix(_ done: ((CLLocation?) -> Void)? = nil) {
        if let done { waiters.append(done) }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
        default:
            finishWaiters(nil)
        }
    }

    /// Geofence around home, kept in step with the saved home. Leaves a matching region alone so an
    /// event that relaunched the app is not dropped by a restart.
    func refreshMonitoring() {
        guard let home = WAWhere.home(),
              manager.authorizationStatus == .authorizedAlways,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
            for r in manager.monitoredRegions { manager.stopMonitoring(for: r) }
            manager.stopMonitoringSignificantLocationChanges()
            return
        }
        let radius = min(WAHome.radius, manager.maximumRegionMonitoringDistance)
        let center = CLLocationCoordinate2D(latitude: home.lat, longitude: home.lon)
        let current = manager.monitoredRegions.first { $0.identifier == "home" } as? CLCircularRegion
        let same = current.map {
            abs($0.center.latitude - center.latitude) < 0.00001
                && abs($0.center.longitude - center.longitude) < 0.00001
                && abs($0.radius - radius) < 1
        } ?? false
        if !same {
            for r in manager.monitoredRegions { manager.stopMonitoring(for: r) }
            let region = CLCircularRegion(center: center, radius: radius, identifier: "home")
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        } else if let current {
            manager.requestState(for: current)
        }
        manager.startMonitoringSignificantLocationChanges()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        refreshMonitoring()
        notify()
    }

    func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        manager.requestState(for: region)
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        record(.home)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        record(.away)
    }

    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        switch state {
        case .inside: record(.home)
        case .outside: record(.away)
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        finishWaiters(loc)
        judge(loc)
        // A moved home may have started to count since the geofence was drawn.
        refreshMonitoring()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finishWaiters(nil)
    }

    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        notify()
    }

    // MARK: - Private

    private func finishWaiters(_ loc: CLLocation?) {
        let w = waiters
        waiters = []
        w.forEach { $0(loc) }
    }

    /// A raw fix only decides when it is clear: away needs the whole accuracy circle outside home,
    /// home needs the point inside. Anything vaguer leaves the place as it was.
    private func judge(_ loc: CLLocation) {
        guard let home = WAWhere.home() else { return }
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 200 else { return }
        let d = loc.distance(from: CLLocation(latitude: home.lat, longitude: home.lon))
        if d > WAHome.radius + loc.horizontalAccuracy {
            record(.away)
        } else if d <= WAHome.radius {
            record(.home)
        }
    }

    /// A keychain write and a ManagedSettings write: milliseconds, well inside the time iOS gives a
    /// background relaunch for a location event.
    private func record(_ place: WAPlace) {
        guard WAWhere.home() != nil else { return }
        WAWhere.fix = WAPlaceFix(place: place, at: Date())
        WALock.sync()
        notify()
    }

    private func notify() {
        DispatchQueue.main.async { self.onChange?() }
    }
}
