import Combine
import CoreLocation
import Foundation

/// Wraps CLLocationManager for foreground map display and background ride tracking.
@MainActor
final class LocationService: NSObject, ObservableObject {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var accuracyAuthorization: CLAccuracyAuthorization
    @Published private(set) var currentLocation: CLLocation?
    @Published private(set) var currentSpeedKmh: Double = 0
    @Published private(set) var currentHeadingDegrees: Double = 0
    @Published private(set) var isHighAccuracyTracking = false
    @Published private(set) var isLocating = false
    @Published var errorMessage: String?

    var onLocationSample: ((GeoPoint) -> Void)?

    private let manager = CLLocationManager()
    private var isUpdatingLocation = false

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        self.accuracyAuthorization = manager.accuracyAuthorization
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    var isAuthorized: Bool {
        let status = manager.authorizationStatus
        return status == .authorizedWhenInUse || status == .authorizedAlways
    }

    var isDeniedOrRestricted: Bool {
        let status = manager.authorizationStatus
        return status == .denied || status == .restricted
    }

    func requestWhenInUseAuthorization() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        accuracyAuthorization = manager.accuracyAuthorization
        guard status == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    func requestAlwaysAuthorization() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }

    func startUpdating() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        accuracyAuthorization = manager.accuracyAuthorization
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            }
            return
        }

        if currentLocation == nil {
            isLocating = true
        }
        errorMessage = nil
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
        isUpdatingLocation = true

        // Use any recently cached OS fix immediately so the user sees their real position fast.
        if currentLocation == nil, let cached = manager.location,
           CLLocationCoordinate2DIsValid(cached.coordinate),
           cached.horizontalAccuracy >= 0 {
            handleLocations([cached])
        }
    }

    /// Triggers an immediate high-accuracy location refresh (e.g. when tapping the location button).
    func refreshLocation() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        accuracyAuthorization = manager.accuracyAuthorization

        switch status {
        case .notDetermined:
            isLocating = true
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            isLocating = false
            errorMessage = "Permiso de ubicación desactivado. Actívalo en Ajustes del iPhone para ver tu ubicación real."
        case .authorizedWhenInUse, .authorizedAlways:
            isLocating = true
            errorMessage = nil
            manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            manager.distanceFilter = kCLDistanceFilterNone
            if isUpdatingLocation {
                manager.stopUpdatingLocation()
            }
            manager.startUpdatingLocation()
            manager.startUpdatingHeading()
            isUpdatingLocation = true

            if let cached = manager.location,
               CLLocationCoordinate2DIsValid(cached.coordinate),
               cached.horizontalAccuracy >= 0,
               abs(cached.timestamp.timeIntervalSinceNow) < 60 {
                handleLocations([cached])
            }
        @unknown default:
            break
        }
    }

    func setHighAccuracyBackgroundTracking(_ enabled: Bool) {
        isHighAccuracyTracking = enabled
        let status = manager.authorizationStatus
        authorizationStatus = status
        let hasBackgroundPermission = status == .authorizedAlways || status == .authorizedWhenInUse
        manager.allowsBackgroundLocationUpdates = enabled && hasBackgroundPermission
        manager.showsBackgroundLocationIndicator = enabled && hasBackgroundPermission

        if enabled {
            manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            manager.distanceFilter = 5
            startUpdating()
        } else {
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = 10
        }
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        isUpdatingLocation = false
        isLocating = false
    }

    private func handleLocations(_ locations: [CLLocation]) {
        // Accept any valid coordinate (including Wi-Fi/cellular/reduced accuracy initial fixes)
        // so the real location is always displayed instead of falling back to a default city.
        guard let latest = locations.last(where: {
            CLLocationCoordinate2DIsValid($0.coordinate) && $0.horizontalAccuracy >= 0
        }) else {
            return
        }

        // Once we have a reasonably accurate fix, relax distanceFilter for battery efficiency
        // while not actively navigating in high-accuracy mode.
        if !isHighAccuracyTracking && latest.horizontalAccuracy <= 65 && manager.distanceFilter == kCLDistanceFilterNone {
            manager.distanceFilter = 10
        }

        // Prefer fresher or meaningfully more accurate readings when already locked on.
        if let existing = currentLocation,
           latest.timestamp.timeIntervalSince(existing.timestamp) < 1.5,
           latest.horizontalAccuracy > existing.horizontalAccuracy + 50 {
            return
        }

        currentLocation = latest
        isLocating = false
        errorMessage = nil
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
        let accuracy = manager.accuracyAuthorization
        Task { @MainActor in
            self.authorizationStatus = status
            self.accuracyAuthorization = accuracy
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.errorMessage = nil
                self.startUpdating()
                if self.isHighAccuracyTracking {
                    self.manager.allowsBackgroundLocationUpdates = true
                    self.manager.showsBackgroundLocationIndicator = true
                }
            } else if status == .denied || status == .restricted {
                self.isLocating = false
                self.errorMessage = "Permiso de ubicación desactivado. Actívalo en Ajustes del iPhone para ver tu ubicación real."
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
        guard heading >= 0 else { return }
        Task { @MainActor in
            if self.currentSpeedKmh < 5 {
                self.currentHeadingDegrees = heading
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let clError = error as? CLError {
            if clError.code == .locationUnknown {
                // Transient while CoreLocation acquires GPS lock; ignore.
                return
            }
            if clError.code == .denied {
                Task { @MainActor in
                    self.isLocating = false
                    self.errorMessage = "Permiso de ubicación denegado. Actívalo en Ajustes del iPhone."
                }
                return
            }
        }
        Task { @MainActor in
            self.isLocating = false
            self.errorMessage = error.localizedDescription
        }
    }
}
