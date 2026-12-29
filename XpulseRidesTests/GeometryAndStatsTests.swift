import XCTest
@testable import XpulseRides

final class GeometryAndStatsTests: XCTestCase {

    func testHaversineDistanceBetweenKnownPoints() {
        // Approx. 1 degree of latitude is ~111.19 km
        let a = GeoPoint(latitude: 4.0, longitude: -74.0)
        let b = GeoPoint(latitude: 5.0, longitude: -74.0)
        let meters = a.distance(to: b)
        XCTAssertEqual(meters, 111_194.9, accuracy: 250.0)
    }

    func testTripStatsComputation() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let mid = start.addingTimeInterval(1800)
        let end = start.addingTimeInterval(3600)

        let samples = [
            GeoPoint(latitude: 4.70, longitude: -74.07, altitudeMeters: 2550, speedKmh: 40, timestamp: start),
            GeoPoint(latitude: 4.80, longitude: -74.07, altitudeMeters: 2620, speedKmh: 75, timestamp: mid),
            GeoPoint(latitude: 4.90, longitude: -74.07, altitudeMeters: 2600, speedKmh: 55, timestamp: end)
        ]

        let stats = TripStats.compute(from: samples, startedAt: start, endedAt: end)
        XCTAssertGreaterThan(stats.distanceMeters, 20_000)
        XCTAssertEqual(stats.durationSeconds, 3600, accuracy: 0.1)
        XCTAssertEqual(stats.maxSpeedKmh, 75, accuracy: 0.1)
        XCTAssertEqual(stats.elevationGainMeters, 70, accuracy: 0.1)
        XCTAssertGreaterThan(stats.averageSpeedKmh, 20)
    }

    func testFuelEstimateCalculation() {
        let estimate = FuelEstimate.compute(distanceMeters: 70_000, kmPerLiter: 35.0, pricePerLiter: 4000)
        XCTAssertEqual(estimate.liters, 2.0, accuracy: 0.001)
        XCTAssertEqual(estimate.estimatedCost ?? 0, 8000, accuracy: 0.1)
    }

    func testFormatters() {
        XCTAssertEqual(RideFormatters.distance(meters: 243), "240 m")
        XCTAssertEqual(RideFormatters.distance(meters: 1550), "1.6 km")
        XCTAssertEqual(RideFormatters.duration(seconds: 3900), "1 h 5 min")
        XCTAssertEqual(RideFormatters.stopwatch(seconds: 3661), "1:01:01")
        XCTAssertEqual(RideFormatters.fuel(liters: 1.5), "1.50 L")
    }
}
