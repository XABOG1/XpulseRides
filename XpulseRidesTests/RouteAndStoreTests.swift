import XCTest
@testable import XpulseRides

final class RouteAndStoreTests: XCTestCase {

    func testLocalStoreRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("XpulseRidesTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalStore(directory: tempDir)
        let stopA = Waypoint(name: "Bogotá", point: GeoPoint(latitude: 4.711, longitude: -74.072))
        let stopB = Waypoint(name: "Guatavita", point: GeoPoint(latitude: 4.936, longitude: -73.835))
        let route = PlannedRoute(
            name: "Ruta Guatavita",
            waypoints: [stopA, stopB],
            polyline: [stopA.point, stopB.point],
            instructions: [
                TurnInstruction(instruction: "Sal hacia el norte", distanceMeters: 500, maneuver: .depart, anchorPoint: stopA.point)
            ],
            totalDistanceMeters: 52_000,
            expectedDurationSeconds: 4_500,
            isFavorite: true
        )

        try store.saveRoutes([route])
        let loaded = store.loadRoutes()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.name, "Ruta Guatavita")
        XCTAssertEqual(loaded.first?.isFavorite, true)
    }

    func testGPXExportContainsCoordinatesAndEscapesXML() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let trip = RecordedTrip(
            title: "Subida & Bajada <Pro>",
            mode: .freeRide,
            startedAt: start,
            endedAt: start.addingTimeInterval(600),
            samples: [
                GeoPoint(latitude: 4.71, longitude: -74.07, altitudeMeters: 2600, timestamp: start)
            ],
            stats: .empty,
            fuelEstimate: FuelEstimate(liters: 0.2, kmPerLiterUsed: 35, estimatedCost: nil)
        )

        let gpx = trip.toGPX()
        XCTAssertTrue(gpx.contains("Subida &amp; Bajada &lt;Pro&gt;"))
        XCTAssertTrue(gpx.contains("lat=\"4.71\" lon=\"-74.07\""))
        XCTAssertTrue(gpx.contains("<ele>2600.0</ele>"))
    }

    func testOSMTileOverlayStyleURLs() {
        let std = OSMTileOverlay(style: .standard)
        XCTAssertEqual(std.maximumZ, 19)
        XCTAssertTrue(std.canReplaceMapContent)
        XCTAssertTrue(std.style.urlTemplate.contains("tile.openstreetmap.org"))

        let topo = OSMTileOverlay(style: .topo)
        XCTAssertEqual(topo.maximumZ, 17)
        XCTAssertTrue(topo.style.urlTemplate.contains("opentopomap.org"))
    }

    func testGeoPointBackwardsCompatibleDecode() throws {
        let legacy = #"{"latitude":4.711,"longitude":-74.072}"#.data(using: .utf8)!
        let point = try JSONDecoder().decode(GeoPoint.self, from: legacy)
        XCTAssertEqual(point.latitude, 4.711, accuracy: 0.0001)
        XCTAssertNil(point.horizontalAccuracyMeters)
    }
}
