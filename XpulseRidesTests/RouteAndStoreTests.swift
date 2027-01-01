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

    func testNavigationStartsAtFirstTurnAndDoesNotSkipWhileParked() {
        // Mirrors the Yopal test route: ~30m north to Calle 24 (left), ~280m west to Av Cra 23 (left),
        // then ~200m south to destination.
        let origin = GeoPoint(latitude: 5.33700, longitude: -72.39800)
        let calle24Corner = GeoPoint(latitude: 5.33727, longitude: -72.39800)     // ~30 m north
        let avCra23Corner = GeoPoint(latitude: 5.33727, longitude: -72.40052)     // ~280 m west
        let destination = GeoPoint(latitude: 5.33547, longitude: -72.40052)       // ~200 m south
        let polyline = [origin, calle24Corner, avCra23Corner, destination]
        let cumulative = GeoPoint.cumulativeDistances(of: polyline)

        let route = PlannedRoute(
            name: "Prueba Yopal",
            waypoints: [
                Waypoint(name: "Mi ubicación", point: origin),
                Waypoint(name: "Destino", point: destination)
            ],
            polyline: polyline,
            instructions: [
                TurnInstruction(
                    instruction: "Da vuelta a la izquierda por Calle 24",
                    distanceMeters: cumulative[1],
                    maneuver: .left,
                    anchorPoint: calle24Corner,
                    distanceAlongRouteMeters: cumulative[1]
                ),
                TurnInstruction(
                    instruction: "Da vuelta a la izquierda por Avenida Carrera 23",
                    distanceMeters: cumulative[2] - cumulative[1],
                    maneuver: .left,
                    anchorPoint: avCra23Corner,
                    distanceAlongRouteMeters: cumulative[2]
                ),
                TurnInstruction(
                    instruction: "Llegaste a Destino",
                    distanceMeters: cumulative[3] - cumulative[2],
                    maneuver: .arrive,
                    anchorPoint: destination,
                    distanceAlongRouteMeters: cumulative[3]
                )
            ],
            totalDistanceMeters: cumulative[3],
            expectedDurationSeconds: 180
        )

        // 1. Parked at origin (~30m before Calle 24): must stay on step 0, never skip to step 1!
        let atOrigin = NavigationProgressTracker.evaluate(
            sample: origin,
            route: route,
            cumulativePolylineDistances: cumulative,
            currentStepIndex: 0,
            lastMatchedSegmentIndex: 0
        )
        XCTAssertEqual(atOrigin.stepIndex, 0)
        XCTAssertEqual(atOrigin.distanceToNextTurnMeters, cumulative[1], accuracy: 1.5)
        XCTAssertEqual(atOrigin.remainingDistanceMeters, cumulative[3], accuracy: 1.5)
        XCTAssertFalse(atOrigin.hasArrived)

        // 2. Small GPS drift 8m north (still ~22m before Calle 24): still must stay on step 0!
        let drifted = GeoPoint(latitude: 5.33707, longitude: -72.39800)
        let afterDrift = NavigationProgressTracker.evaluate(
            sample: drifted,
            route: route,
            cumulativePolylineDistances: cumulative,
            currentStepIndex: atOrigin.stepIndex,
            lastMatchedSegmentIndex: atOrigin.matchedSegmentIndex
        )
        XCTAssertEqual(afterDrift.stepIndex, 0)
        XCTAssertGreaterThan(afterDrift.distanceToNextTurnMeters, 18)

        // 3. Turned left onto Calle 24 (~16m past the corner): advances cleanly to step 1!
        let onCalle24 = GeoPoint(latitude: 5.33727, longitude: -72.39815)
        let afterFirstTurn = NavigationProgressTracker.evaluate(
            sample: onCalle24,
            route: route,
            cumulativePolylineDistances: cumulative,
            currentStepIndex: afterDrift.stepIndex,
            lastMatchedSegmentIndex: afterDrift.matchedSegmentIndex
        )
        XCTAssertEqual(afterFirstTurn.stepIndex, 1)
        XCTAssertEqual(afterFirstTurn.distanceToNextTurnMeters, cumulative[2] - cumulative[1] - 16.6, accuracy: 2.0)

        // 4. Off-route sample 120m away must NOT advance instructions.
        let farOffRoute = GeoPoint(latitude: 5.33835, longitude: -72.39900)
        let offRouteSnap = NavigationProgressTracker.evaluate(
            sample: farOffRoute,
            route: route,
            cumulativePolylineDistances: cumulative,
            currentStepIndex: afterFirstTurn.stepIndex,
            lastMatchedSegmentIndex: afterFirstTurn.matchedSegmentIndex
        )
        XCTAssertEqual(offRouteSnap.stepIndex, 1)
        XCTAssertGreaterThan(offRouteSnap.distanceFromPolylineMeters, 100)

        // 5. Reaching destination triggers arrival only on the final step.
        let nearDest = GeoPoint(latitude: 5.33555, longitude: -72.40052)
        let arrivedSnap = NavigationProgressTracker.evaluate(
            sample: nearDest,
            route: route,
            cumulativePolylineDistances: cumulative,
            currentStepIndex: 2,
            lastMatchedSegmentIndex: 2
        )
        XCTAssertEqual(arrivedSnap.stepIndex, 2)
        XCTAssertTrue(arrivedSnap.hasArrived)
    }

    func testLegacyRouteNormalizationFixesAnchorsAndDuplicateArrival() {
        let p0 = GeoPoint(latitude: 5.33700, longitude: -72.39800)
        let p1 = GeoPoint(latitude: 5.33727, longitude: -72.39800)
        let p2 = GeoPoint(latitude: 5.33727, longitude: -72.40052)
        let polyline = [p0, p1, p2]
        let cumulative = GeoPoint.cumulativeDistances(of: polyline)

        // Simulate a legacy v1 route whose anchors were saved at `step.polyline.first`
        // and which had a duplicate 0m arrival step appended.
        let legacyRoute = PlannedRoute(
            name: "Legacy",
            waypoints: [
                Waypoint(name: "Origen", point: p0),
                Waypoint(name: "Calle 9", point: p2)
            ],
            polyline: polyline,
            instructions: [
                TurnInstruction(instruction: "Da vuelta a la izquierda por Calle 24", distanceMeters: cumulative[1], maneuver: .left, anchorPoint: p0),
                TurnInstruction(instruction: "Llegaste al destino", distanceMeters: cumulative[2] - cumulative[1], maneuver: .arrive, anchorPoint: p1),
                TurnInstruction(instruction: "Llegaste a Calle 9", distanceMeters: 0, maneuver: .arrive, anchorPoint: p2)
            ],
            totalDistanceMeters: cumulative[2],
            expectedDurationSeconds: 60,
            instructionsAnchorVersion: nil
        )

        let upgraded = legacyRoute.withNormalizedNavigationAnchors()
        XCTAssertEqual(upgraded.instructionsAnchorVersion, PlannedRoute.currentAnchorVersion)
        XCTAssertEqual(upgraded.instructions.count, 2)
        XCTAssertEqual(upgraded.instructions[0].anchorPoint.latitude, p1.latitude, accuracy: 0.00001)
        XCTAssertEqual(upgraded.instructions[0].anchorPoint.longitude, p1.longitude, accuracy: 0.00001)
        XCTAssertEqual(upgraded.instructions[0].distanceAlongRouteMeters ?? 0, cumulative[1], accuracy: 1.0)
        XCTAssertEqual(upgraded.instructions[1].instruction, "Llegaste a Calle 9")
        XCTAssertEqual(upgraded.instructions[1].distanceAlongRouteMeters ?? 0, cumulative[2], accuracy: 1.0)
    }

    func testSelfOverlappingOutAndBackRouteStaysMonotonic() {
        let a = GeoPoint(latitude: 5.3350, longitude: -72.4000)
        let b = GeoPoint(latitude: 5.3370, longitude: -72.4000)
        // Return leg overlaps outbound leg
        let polyline = [a, b, a]
        let cumulative = GeoPoint.cumulativeDistances(of: polyline)

        let route = PlannedRoute(
            name: "Ida y vuelta",
            waypoints: [Waypoint(name: "A", point: a), Waypoint(name: "B", point: b), Waypoint(name: "A", point: a)],
            polyline: polyline,
            instructions: [
                TurnInstruction(instruction: "Gira en U", distanceMeters: cumulative[1], maneuver: .uTurnLeft, anchorPoint: b, distanceAlongRouteMeters: cumulative[1]),
                TurnInstruction(instruction: "Llegaste a A", distanceMeters: cumulative[2] - cumulative[1], maneuver: .arrive, anchorPoint: a, distanceAlongRouteMeters: cumulative[2])
            ],
            totalDistanceMeters: cumulative[2],
            expectedDurationSeconds: 120
        )

        let outboundMid = GeoPoint(latitude: 5.3360, longitude: -72.4000)
        let snap = NavigationProgressTracker.evaluate(
            sample: outboundMid,
            route: route,
            cumulativePolylineDistances: cumulative,
            currentStepIndex: 0,
            lastMatchedSegmentIndex: 0
        )
        XCTAssertEqual(snap.stepIndex, 0)
        XCTAssertEqual(snap.matchedSegmentIndex, 0)
        XCTAssertEqual(snap.distanceToNextTurnMeters, cumulative[1] * 0.5, accuracy: 2.0)
        XCTAssertFalse(snap.hasArrived)

        // Return leg passes the exact same coordinate and must remain locked on segment 1.
        let returnSnap = NavigationProgressTracker.evaluate(
            sample: outboundMid,
            route: route,
            cumulativePolylineDistances: cumulative,
            currentStepIndex: 1,
            lastMatchedSegmentIndex: 1
        )
        XCTAssertEqual(returnSnap.stepIndex, 1)
        XCTAssertEqual(returnSnap.matchedSegmentIndex, 1)
        XCTAssertEqual(returnSnap.distanceToNextTurnMeters, (cumulative[2] - cumulative[1]) * 0.5, accuracy: 2.0)
        XCTAssertFalse(returnSnap.hasArrived)
    }
}
