import CoreLocation
import Foundation

/// Knows whether the phone is at home, at the gym or at school, for the WhatsApp lock. Two sources,
/// both of which wake the app even when it is closed: a geofence around each place (enter / leave)
/// and significant location changes (moves of about 500 m). Each event writes the place to the Vault
/// and re-runs the WhatsApp lock, so leaving takes it down and coming back puts it up again.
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

    /// The places watched: the saved home, and the gym and school baked into the build.
    private func circles() -> [(WAPlace, WACircle)] {
        var out: [(WAPlace, WACircle)] = []
        if let h = WAWhere.home() {
            out.append((.home, WACircle(lat: h.lat, lon: h.lon, radius: WAHome.radius)))
        }
        for (place, key) in [(WAPlace.gym, "FBGym"), (WAPlace.school, "FBSchool")] {
            if let c = WACircle(Bundle.main.object(forInfoDictionaryKey: key) as? String) {
                out.append((place, c))
            }
        }
        return out
    }

    /// One geofence per place, kept in step. Leaves a matching region alone so an event that
    /// relaunched the app is not dropped by a restart.
    func refreshMonitoring() {
        let wanted = circles()
        guard !wanted.isEmpty,
              manager.authorizationStatus == .authorizedAlways,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
            for r in manager.monitoredRegions { manager.stopMonitoring(for: r) }
            manager.stopMonitoringSignificantLocationChanges()
            return
        }
        for r in manager.monitoredRegions where !wanted.contains(where: { $0.0.rawValue == r.identifier }) {
            manager.stopMonitoring(for: r)
        }
        for (place, c) in wanted {
            let radius = min(c.radius, manager.maximumRegionMonitoringDistance)
            let center = CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon)
            let current = manager.monitoredRegions.first { $0.identifier == place.rawValue } as? CLCircularRegion
            if let current,
               abs(current.center.latitude - center.latitude) < 0.00001,
               abs(current.center.longitude - center.longitude) < 0.00001,
               abs(current.radius - radius) < 1 {
                manager.requestState(for: current)
            } else {
                // The same identifier replaces the old region.
                let region = CLCircularRegion(center: center, radius: radius, identifier: place.rawValue)
                region.notifyOnEntry = true
                region.notifyOnExit = true
                manager.startMonitoring(for: region)
            }
        }
        manager.startMonitoringSignificantLocationChanges()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Location switched off: nothing is known any more, which counts as locked.
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            WAWhere.inside = [:]
            WAWhere.fix = nil
            WALock.sync()
        }
        refreshMonitoring()
        notify()
    }

    func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        manager.requestState(for: region)
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        record([region.identifier: true])
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        record([region.identifier: false])
    }

    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        switch state {
        case .inside: record([region.identifier: true])
        case .outside: record([region.identifier: false])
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

    /// A raw fix only decides when it is clear: outside needs the whole accuracy circle out, inside
    /// needs the point in. Anything vaguer leaves that place as it was.
    private func judge(_ loc: CLLocation) {
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 200 else { return }
        var seen: [String: Bool] = [:]
        for (place, c) in circles() {
            let d = loc.distance(from: CLLocation(latitude: c.lat, longitude: c.lon))
            if d > c.radius + loc.horizontalAccuracy {
                seen[place.rawValue] = false
            } else if d <= c.radius {
                seen[place.rawValue] = true
            }
        }
        if !seen.isEmpty { record(seen) }
    }

    /// A keychain write and a ManagedSettings write: milliseconds, well inside the time iOS gives a
    /// background relaunch for a location event.
    private func record(_ seen: [String: Bool]) {
        // First: reading the circles lets a moved home take over, which forgets the old answer.
        let watched = circles().map(\.0)
        let inside = WAWhere.inside.merging(seen) { _, new in new }
        WAWhere.inside = inside
        guard let place = WAWhere.place(from: inside, watched: watched) else { return }
        WAWhere.fix = WAPlaceFix(place: place, at: Date())
        WALock.sync()
        notify()
    }

    private func notify() {
        DispatchQueue.main.async { self.onChange?() }
    }
}
