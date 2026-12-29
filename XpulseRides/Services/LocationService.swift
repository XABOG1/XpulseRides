import Combine
import CoreLocation
import Foundation

/// Wraps CLLocationManager for foreground map display and background ride tracking.
@MainActor
final class LocationService: NSObject, ObservableObject {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var currentLocation: CLLocation?
    @Published private(set) var currentSpeedKmh: Double = 0
    @Published private(set) var currentHeadingDegrees: Double = 0
    @Published private(set) var isHighAccuracyTracking = false
    @Published var errorMessage: String?

    var onLocationSample: ((GeoPoint) -> Void)?

    private let manager = CLLocationManager()

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 5
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    func requestWhenInUseAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    func requestAlwaysAuthorization() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }

    func startUpdating() {
        guard authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways else {
            requestWhenInUseAuthorization()
            return
        }
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func setHighAccuracyBackgroundTracking(_ enabled: Bool) {
        isHighAccuracyTracking = enabled
        manager.allowsBackgroundLocationUpdates = enabled && authorizationStatus == .authorizedAlways
        manager.showsBackgroundLocationIndicator = enabled
        if enabled {
            manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            manager.distanceFilter = 5
            startUpdating()
        } else {
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            manager.distanceFilter = 15
        }
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    private func handleLocations(_ locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        guard latest.horizontalAccuracy >= 0 && latest.horizontalAccuracy <= 65 else { return }
        currentLocation = latest
        currentSpeedKmh = latest.speed >= 0 ? latest.speed * 3.6 : 0
        if latest.course >= 0 {
            currentHeadingDegrees = latest.course
        }
        onLocationSample?(GeoPoint(location: latest))
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.startUpdating()
                if self.isHighAccuracyTracking && status == .authorizedAlways {
                    self.manager.allowsBackgroundLocationUpdates = true
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            self.handleLocations(locations)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            if self.currentSpeedKmh < 5 {
                self.currentHeadingDegrees = heading
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.errorMessage = error.localizedDescription
        }
    }
}
