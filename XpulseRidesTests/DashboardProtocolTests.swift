import CoreBluetooth
import XCTest
@testable import XpulseRides

final class DashboardProtocolTests: XCTestCase {

    func testTemplateEncoderHeaderLengthAndCRC() {
        let encoder = TemplateDashboardEncoder()
        let payload = DashboardTurnPayload(
            maneuver: .right,
            distanceToTurnMeters: 350,
            remainingDistanceMeters: 12_400,
            etaSeconds: 900,
            roadName: "Carrera 7",
            currentSpeedKmh: 62,
            isNavigating: true
        )

        let data = encoder.encode(payload)
        let bytes = Array(data)

        // Header "XR" v1
        XCTAssertEqual(bytes[0], 0x58)
        XCTAssertEqual(bytes[1], 0x52)
        XCTAssertEqual(bytes[2], 0x01)
        // Flags: navigating
        XCTAssertEqual(bytes[3], 0x01)
        // Maneuver: right = 6
        XCTAssertEqual(bytes[4], 6)
        // Turn distance: 350 = 0x015E
        XCTAssertEqual(bytes[5], 0x01)
        XCTAssertEqual(bytes[6], 0x5E)
        // Remaining hectometers: 124 = 0x007C
        XCTAssertEqual(bytes[7], 0x00)
        XCTAssertEqual(bytes[8], 0x7C)
        // Speed
        XCTAssertEqual(bytes[9], 62)

        // Label length and CRC-8 verification
        let labelLength = Int(bytes[10])
        XCTAssertEqual(bytes.count, 11 + labelLength + 1)
        let expectedCRC = TemplateDashboardEncoder.crc8(Array(bytes.dropLast()))
        XCTAssertEqual(bytes.last, expectedCRC)
    }

    func testTemplateEncoderTruncatesLongUTF8Safely() {
        let encoder = TemplateDashboardEncoder()
        let payload = DashboardTurnPayload(
            maneuver: .roundabout,
            distanceToTurnMeters: 99_999,
            remainingDistanceMeters: 500,
            etaSeconds: 60,
            roadName: "Avenida Circunvalación Norte de Montaña",
            currentSpeedKmh: 300,
            isNavigating: true
        )

        let bytes = Array(encoder.encode(payload))
        // Clamped uint16 distance and uint8 speed
        XCTAssertEqual(bytes[5], 0xFF)
        XCTAssertEqual(bytes[6], 0xFF)
        XCTAssertEqual(bytes[9], 0xFF)

        let labelLen = Int(bytes[10])
        XCTAssertLessThanOrEqual(labelLen, 24)
        let labelData = Data(bytes[11..<(11 + labelLen)])
        XCTAssertNotNil(String(data: labelData, encoding: .utf8))
    }

    func testManeuverInference() {
        XCTAssertEqual(ManeuverType.infer(from: "Gira a la izquierda en Calle 10"), .left)
        XCTAssertEqual(ManeuverType.infer(from: "En la glorieta toma la segunda salida"), .roundabout)
        XCTAssertEqual(ManeuverType.infer(from: "Llegaste a tu destino"), .arrive)
        XCTAssertEqual(ManeuverType.infer(from: "Mantente a la derecha"), .slightRight)
    }

    func testSafeCBUUIDRejectsInvalidHex() {
        XCTAssertNil(CBUUID(safeString: ""))
        XCTAssertNil(CBUUID(safeString: "XXXX"))
        XCTAssertNil(CBUUID(safeString: "ZZZZZZZZ"))
        XCTAssertNotNil(CBUUID(safeString: "FFF0"))
        XCTAssertNotNil(CBUUID(safeString: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"))
    }

    func testXpulseDeviceHeuristic() {
        let xpulse = DiscoveredDashboard(id: UUID(), name: "HERO XPULSE 200", rssi: -60, advertisedServiceUUIDs: [])
        let generic = DiscoveredDashboard(id: UUID(), name: "AirPods", rssi: -55, advertisedServiceUUIDs: [])
        XCTAssertTrue(xpulse.isLikelyXpulseOrMoto)
        XCTAssertFalse(generic.isLikelyXpulseOrMoto)
    }

    func testRiderSettingsBackwardsCompatibleDecode() throws {
        let legacyJSON = """
        {
          "requireDashboardToStartRoute": true,
          "autoRecordFreeRideWhenConnected": false,
          "voiceGuidanceEnabled": true,
          "fuelEfficiencyKmPerLiter": 38.0,
          "currencySymbol": "$",
          "bleConfig": {
            "serviceUUID": "0000FFF0-0000-1000-8000-00805F9B34FB",
            "txCharacteristicUUID": "0000FFF1-0000-1000-8000-00805F9B34FB",
            "notifyCharacteristicUUID": "0000FFF2-0000-1000-8000-00805F9B34FB",
            "requireServiceFilterDuringScan": false
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(RiderSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.mapStyle, .standard)
        XCTAssertEqual(decoded.fuelEfficiencyKmPerLiter, 38.0)
        XCTAssertTrue(decoded.bleConfig.autoDiscoverAllServices)
        XCTAssertTrue(decoded.bleConfig.autoReconnect)
        XCTAssertNil(decoded.bleConfig.lastDeviceId)
    }
}
