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

    func testDistanceToSegmentAndPolyline() {
        // Yopal-like east-west straight road segment (~1 km)
        let a = GeoPoint(latitude: 5.3370, longitude: -72.4000)
        let b = GeoPoint(latitude: 5.3370, longitude: -72.3910)

        // Point directly on segment midpoint -> ~0 m
        let onRoute = GeoPoint(latitude: 5.3370, longitude: -72.3955)
        XCTAssertEqual(onRoute.distance(toSegmentStart: a, end: b), 0, accuracy: 1.0)

        // Point ~111 m north of segment midpoint -> ~111 m (clearly off-route)
        let offRoute = GeoPoint(latitude: 5.3380, longitude: -72.3955)
        XCTAssertEqual(offRoute.distance(toSegmentStart: a, end: b), 111.1, accuracy: 2.0)

        // Point past segment end clamps to endpoint B
        let beyond = GeoPoint(latitude: 5.3370, longitude: -72.3900)
        XCTAssertEqual(beyond.distance(toSegmentStart: a, end: b), beyond.distance(to: b), accuracy: 2.0)

        // Empty and single-point polyline edge cases
        XCTAssertEqual(GeoPoint.minimumDistance(from: offRoute, toPolyline: []), .infinity)
        XCTAssertEqual(GeoPoint.minimumDistance(from: offRoute, toPolyline: [a]), offRoute.distance(to: a), accuracy: 0.5)

        // Multi-segment L-shaped polyline matches nearest segment
        let c = GeoPoint(latitude: 5.3420, longitude: -72.3910)
        let nearVertical = GeoPoint(latitude: 5.3395, longitude: -72.3912)
        let distToPolyline = GeoPoint.minimumDistance(from: nearVertical, toPolyline: [a, b, c])
        XCTAssertLessThan(distToPolyline, 30.0)
        XCTAssertGreaterThan(distToPolyline, 15.0)
    }

    func testSignedTurnAngles() {
        let south = GeoPoint(latitude: 5.330, longitude: -72.400)
        let center = GeoPoint(latitude: 5.335, longitude: -72.400)
        let north = GeoPoint(latitude: 5.340, longitude: -72.400)
        let east = GeoPoint(latitude: 5.335, longitude: -72.395)
        let west = GeoPoint(latitude: 5.335, longitude: -72.405)

        XCTAssertEqual(GeoPoint.signedTurnAngle(from: south, through: center, to: north), 0, accuracy: 2.0)
        XCTAssertEqual(GeoPoint.signedTurnAngle(from: south, through: center, to: east), 90, accuracy: 2.0)
        XCTAssertEqual(GeoPoint.signedTurnAngle(from: south, through: center, to: west), -90, accuracy: 2.0)
    }

    func testPolylineProjectionAndInterpolation() {
        let p0 = GeoPoint(latitude: 5.3350, longitude: -72.4000)
        let p1 = GeoPoint(latitude: 5.3350, longitude: -72.3990) // ~111 m east
        let p2 = GeoPoint(latitude: 5.3340, longitude: -72.3990) // ~111 m south
        let polyline = [p0, p1, p2]
        let cumulative = GeoPoint.cumulativeDistances(of: polyline)
        XCTAssertEqual(cumulative.count, 3)
        XCTAssertEqual(cumulative[0], 0, accuracy: 0.01)
        XCTAssertGreaterThan(cumulative[1], 100)
        XCTAssertGreaterThan(cumulative[2], 210)

        let midFirstLeg = GeoPoint(latitude: 5.33505, longitude: -72.3995)
        let proj = GeoPoint.project(point: midFirstLeg, ontoPolyline: polyline, cumulativeDistances: cumulative)
        XCTAssertNotNil(proj)
        XCTAssertEqual(proj?.segmentIndex, 0)
        XCTAssertEqual(proj?.distanceAlongRouteMeters ?? 0, cumulative[1] * 0.5, accuracy: 2.0)
        XCTAssertEqual(proj?.distanceFromPolylineMeters ?? 0, 5.6, accuracy: 1.5)

        let interpolated = GeoPoint.point(alongPolyline: polyline, atDistance: cumulative[1])
        XCTAssertEqual(interpolated?.latitude ?? 0, p1.latitude, accuracy: 0.00001)
        XCTAssertEqual(interpolated?.longitude ?? 0, p1.longitude, accuracy: 0.00001)
    }
}
