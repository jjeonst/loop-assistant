import CoreLocation

/// Finds the Mac's current location, once, and only when a request needs it.
final class Locator: NSObject, CLLocationManagerDelegate {
    static let shared = Locator()
    private let manager = CLLocationManager()
    private var waiting: [(CLLocation?) -> Void] = []
    private var timeout: Timer?

    private override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
    }

    /// Calls back on the main thread, with nil when access is off or nothing was found.
    func find(_ completion: @escaping (CLLocation?) -> Void) {
        if let known = manager.location, -known.timestamp.timeIntervalSinceNow < 300 { return completion(known) }
        waiting.append(completion)
        guard waiting.count == 1 else { return }
        ask()
    }

    private func ask() {
        switch manager.authorizationStatus {
        case .notDetermined:
            // macOS shows its own dialog; give the user time to read it.
            wait(45)
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted: finish(nil)
        default:
            wait(10)
            manager.requestLocation()
        }
    }

    private func wait(_ seconds: Double) {
        timeout?.invalidate()
        timeout = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.finish(nil) }
    }

    private func finish(_ location: CLLocation?) {
        timeout?.invalidate()
        let callbacks = waiting
        waiting = []
        callbacks.forEach { $0(location) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if !waiting.isEmpty, manager.authorizationStatus != .notDetermined { ask() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { finish(locations.last) }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(nil) }
}
