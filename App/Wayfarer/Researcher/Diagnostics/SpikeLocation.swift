@preconcurrency import CoreLocation
import Foundation
import Observation

/// One shared location manager for the spike checks. While any check holds it, location runs
/// with background updates and a `CLBackgroundActivitySession`, which is what keeps the app
/// running in the background (locked, or with Google Maps in front).
@Observable
final class SpikeLocation: NSObject, CLLocationManagerDelegate {
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var lastFix: CLLocation?
    private(set) var lastHeading: CLHeading?
    private(set) var lastError: String?
    private(set) var holders: Set<String> = []

    var isRunning: Bool { !holders.isEmpty }
    static var headingAvailable: Bool { CLLocationManager.headingAvailable() }

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var fixHandlers: [String: (CLLocation) -> Void] = [:]
    @ObservationIgnored private var headingHandlers: [String: (CLHeading) -> Void] = [:]

    override init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    /// Starts location for `holder` (a check's name). `onFix` gets every fix until `stop(for:)`.
    func start(for holder: String, onFix: ((CLLocation) -> Void)? = nil) {
        holders.insert(holder)
        fixHandlers[holder] = onFix
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        if backgroundSession == nil {
            backgroundSession = CLBackgroundActivitySession()
        }
        manager.startUpdatingLocation()
    }

    func stop(for holder: String) {
        holders.remove(holder)
        fixHandlers[holder] = nil
        if holders.isEmpty {
            manager.stopUpdatingLocation()
            backgroundSession?.invalidate()
            backgroundSession = nil
        }
    }

    func startHeading(for holder: String, onHeading: @escaping (CLHeading) -> Void) {
        headingHandlers[holder] = onHeading
        manager.headingFilter = kCLHeadingFilterNone
        manager.headingOrientation = .portrait
        manager.startUpdatingHeading()
    }

    func stopHeading(for holder: String) {
        headingHandlers[holder] = nil
        if headingHandlers.isEmpty {
            manager.stopUpdatingHeading()
        }
    }

    // MARK: CLLocationManagerDelegate (called on the main thread, where the manager was made)

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            for location in locations {
                lastFix = location
                for handler in fixHandlers.values { handler(location) }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        MainActor.assumeIsolated {
            lastHeading = newHeading
            for handler in headingHandlers.values { handler(newHeading) }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated { authorization = status }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let text = String(describing: error)
        MainActor.assumeIsolated { lastError = text }
    }
}

extension CLAuthorizationStatus {
    var label: String {
        switch self {
        case .notDetermined: "Not asked yet"
        case .restricted: "Restricted"
        case .denied: "Denied"
        case .authorizedAlways: "Always"
        case .authorizedWhenInUse: "When in use"
        @unknown default: "Unknown"
        }
    }
}
