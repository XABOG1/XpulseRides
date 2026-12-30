import Combine
import CoreLocation
import Foundation

/// Records guided routes and automatic free-ride journeys while tracking live telemetry.
@MainActor
final class TripRecorderService: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var currentMode: TripMode = .freeRide
    @Published private(set) var currentTitle: String = ""
    @Published private(set) var startedAt: Date?
    @Published private(set) var recordedSamples: [GeoPoint] = []
    @Published private(set) var liveStats: TripStats = .empty

    private var activeRouteId: UUID?
    private var timer: Timer?

    func start(mode: TripMode, title: String, routeId: UUID? = nil) {
        guard !isRecording else { return }
        isRecording = true
        currentMode = mode
        currentTitle = title
        activeRouteId = routeId
        startedAt = Date()
        recordedSamples = []
        liveStats = .empty

        timer?.invalidate()
        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshElapsedStats()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    func appendSample(_ sample: GeoPoint) {
        guard isRecording else { return }
        guard CLLocationCoordinate2DIsValid(sample.coordinate) else { return }

        // Skip very coarse fixes (> 100 m) once we already have a point so indoor jitter
        // doesn't inflate distance or speed statistics.
        if !recordedSamples.isEmpty, let accuracy = sample.horizontalAccuracyMeters, accuracy > 100 {
            return
        }

        if let last = recordedSamples.last {
            // Skip duplicate stationary jitter under 4 meters
            if last.distance(to: sample) < 4.0 {
                return
            }
        }
        recordedSamples.append(sample)
        refreshElapsedStats()
    }

    private func refreshElapsedStats() {
        guard let startedAt else { return }
        liveStats = TripStats.compute(from: recordedSamples, startedAt: startedAt, endedAt: Date())
    }

    func finish(kmPerLiter: Double, pricePerLiter: Double?, minimumDistanceMeters: Double = 30) -> RecordedTrip? {
        guard isRecording, let startedAt else { return nil }
        timer?.invalidate()
        timer = nil

        let endedAt = Date()
        let samples = recordedSamples
        let stats = TripStats.compute(from: samples, startedAt: startedAt, endedAt: endedAt)
        let mode = currentMode
        let title = currentTitle.isEmpty ? "Trayecto \(RideFormatters.dateTime(startedAt))" : currentTitle
        let routeId = activeRouteId

        // Reset recorder state
        isRecording = false
        recordedSamples = []
        liveStats = .empty
        self.startedAt = nil
        self.activeRouteId = nil

        // Ignore accidental empty/micro recordings in free-ride mode
        if mode == .freeRide && stats.distanceMeters < minimumDistanceMeters {
            return nil
        }

        let fuel = FuelEstimate.compute(
            distanceMeters: stats.distanceMeters,
            kmPerLiter: kmPerLiter,
            pricePerLiter: pricePerLiter
        )

        return RecordedTrip(
            title: title,
            mode: mode,
            routeId: routeId,
            startedAt: startedAt,
            endedAt: endedAt,
            samples: samples,
            stats: stats,
            fuelEstimate: fuel
        )
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        isRecording = false
        recordedSamples = []
        liveStats = .empty
        startedAt = nil
        activeRouteId = nil
    }
}
