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
        XCTAssertEqual(ManeuverType.infer(from: "Rotonda a la izquierda"), .roundaboutLeft)
        XCTAssertEqual(ManeuverType.infer(from: "Rotonda a la derecha"), .roundaboutRight)
        XCTAssertEqual(ManeuverType.infer(from: "Llegaste a tu destino"), .arrive)
        XCTAssertEqual(ManeuverType.infer(from: "Mantente a la derecha"), .keepRight)
        XCTAssertEqual(ManeuverType.infer(from: "Bifurcación hacia la izquierda"), .forkLeft)
        XCTAssertEqual(ManeuverType.infer(from: "Vifurcación hacia la derecha"), .forkRight)
        XCTAssertEqual(ManeuverType.infer(from: "Rampa a la izquierda"), .rampLeft)
        XCTAssertEqual(ManeuverType.infer(from: "Toma la salida a la derecha"), .rampRight)
        XCTAssertEqual(ManeuverType.infer(from: "Incorpórate a la autopista"), .merge)
        XCTAssertEqual(ManeuverType.infer(from: "Giro en U a la derecha"), .uTurnRight)
        XCTAssertEqual(ManeuverType.infer(from: "Sentido equivocado"), .reroute)
    }

    func testHeroRideGuideAllGlossaryLetters() {
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .arrive), "H")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .forkLeft), "Q")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .forkRight), "R")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .keepLeft), "Z")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .keepRight), "X")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .merge), "G")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .rampLeft), "K")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .rampRight), "L")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .roundaboutLeft), "U")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .roundaboutRight), "N")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .straight), "G")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .left), "I")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .right), "J")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .sharpLeft), "E")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .sharpRight), "F")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .slightLeft), "C")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .slightRight), "D")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .uTurnLeft), "O")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .uTurnRight), "P")
        XCTAssertEqual(HeroRideGuideEncoder.turnLetter(for: .reroute), "B")
    }

    func testHeroRideGuideDistanceAndSanitization() {
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 0).0, "00000")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 0).1, "1")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 50).0, "00050")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 50).1, "1")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 160).0, "00160")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 160).1, "1")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 1240).0, "001.2")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 1240).1, "k")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 2000).0, "00002")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 2000).1, "k")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 12_000).0, "00012")
        XCTAssertEqual(HeroRideGuideEncoder.formatStepDistance(meters: 12_000).1, "k")

        // Ensure no trailing spaces slip into step distance fields (0x20 renders as '0' on Xpulse 200 LCD).
        for sample in [5, 25, 50, 100, 160, 170, 300, 500, 950, 1240, 2000, 12_000] {
            XCTAssertFalse(HeroRideGuideEncoder.formatStepDistance(meters: sample).0.contains(" "))
        }

        XCTAssertEqual(HeroRideGuideEncoder.formatRemainingDistance(meters: 500).0, "00500")
        XCTAssertEqual(HeroRideGuideEncoder.formatRemainingDistance(meters: 500).1, "1")
        XCTAssertEqual(HeroRideGuideEncoder.formatRemainingDistance(meters: 4700).0, "004.7")
        XCTAssertEqual(HeroRideGuideEncoder.formatRemainingDistance(meters: 4700).1, "k")
        XCTAssertEqual(HeroRideGuideEncoder.formatRemainingDistance(meters: 12_000).0, "00012")
        XCTAssertEqual(HeroRideGuideEncoder.formatRemainingDistance(meters: 12_000).1, "k")

        let sanitized = HeroRideGuideEncoder.sanitizeRoadName("Vía 10 / Yopal")
        XCTAssertEqual(sanitized.count, 18)
        XCTAssertFalse(sanitized.contains("/"))
        XCTAssertEqual(sanitized, "Via 10 Yopal~~~~~~")
    }

    func testHeroRideGuideExtendedAndShortFrames() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let arrival = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 23, minute: 14))!

        // Ensure deterministic clock via local helper check
        let clockLower = HeroRideGuideEncoder.formatClock(date: arrival, lowercase: true, calendar: calendar)
        let clockUpper = HeroRideGuideEncoder.formatClock(date: arrival, lowercase: false, calendar: calendar)
        XCTAssertEqual(clockLower, "11p14m")
        XCTAssertEqual(clockUpper, "11P14M")

        let payload = DashboardTurnPayload(
            maneuver: .right,
            distanceToTurnMeters: 160,
            remainingDistanceMeters: 4700,
            etaSeconds: 330,
            roadName: "Av / Principal",
            currentSpeedKmh: 40,
            isNavigating: true,
            roundaboutExit: 0,
            isGPSLost: false,
            arrivalDate: arrival
        )

        let extEncoder = HeroRideGuideEncoder(frameMode: .extended191, useNearTurnLowercase: true)
        let extData = extEncoder.navigationFrame(payload)
        XCTAssertEqual(extData.first, 0x0A)
        XCTAssertEqual(extData.last, 0x0A)
        let extBody = String(data: extData.subdata(in: 1..<(extData.count - 1)), encoding: .ascii)!
        XCTAssertEqual(extBody.count, 48)
        XCTAssertTrue(extBody.hasPrefix("1j001601"))
        XCTAssertEqual(String(extBody.dropFirst(14)), "000004.7k~~~~~04Av Principal~~~~~~")

        let shortEncoder = HeroRideGuideEncoder(frameMode: .short191, useNearTurnLowercase: false)
        let shortData = shortEncoder.navigationFrame(payload)
        let shortBody = String(data: shortData.subdata(in: 1..<(shortData.count - 1)), encoding: .ascii)!
        XCTAssertEqual(shortBody.count, 17)
        XCTAssertTrue(shortBody.hasPrefix("1J001601"))

        let leg18 = HeroRideGuideEncoder(frameMode: .legacy18).navigationFrame(payload)
        let leg18Body = String(data: leg18.subdata(in: 1..<(leg18.count - 1)), encoding: .ascii)!
        XCTAssertEqual(leg18Body, "1J00160105M30S00")

        let leg19 = HeroRideGuideEncoder(frameMode: .legacy19).navigationFrame(payload)
        let leg19Body = String(data: leg19.subdata(in: 1..<(leg19.count - 1)), encoding: .ascii)!
        XCTAssertEqual(leg19Body, "1J00160105M30S000")

        let leg24 = HeroRideGuideEncoder(frameMode: .legacy24).navigationFrame(payload)
        let leg24Body = String(data: leg24.subdata(in: 1..<(leg24.count - 1)), encoding: .ascii)!
        XCTAssertEqual(leg24Body.count, 23)
        XCTAssertTrue(leg24Body.hasPrefix("1J00160105M30S000"))
    }

    func testHeroRideGuideStatusAndCancelledFrames() {
        let encoder = HeroRideGuideEncoder(frameMode: .extended191, riderName: "XpulseRides")
        let status = encoder.phoneStatusFrame(batteryPercent: 85, networkLevel: 2)
        XCTAssertEqual(String(data: status, encoding: .ascii), "\n342XpulseRides\n")
        XCTAssertEqual(HeroRideGuideEncoder.batteryBucket(percent: 15), 0)
        XCTAssertEqual(HeroRideGuideEncoder.batteryBucket(percent: 30), 1)
        XCTAssertEqual(HeroRideGuideEncoder.batteryBucket(percent: 50), 2)
        XCTAssertEqual(HeroRideGuideEncoder.batteryBucket(percent: 70), 3)
        XCTAssertEqual(HeroRideGuideEncoder.batteryBucket(percent: 90), 4)

        let cancel = encoder.cancelledFrame()
        let cancelBody = String(data: cancel.subdata(in: 1..<(cancel.count - 1)), encoding: .ascii)!
        XCTAssertTrue(cancelBody.hasPrefix("1G00000100a00m000"))
        XCTAssertEqual(cancelBody.count, 48)
    }

    func testSafeCBUUIDRejectsInvalidHex() {
        XCTAssertNil(CBUUID(safeString: ""))
        XCTAssertNil(CBUUID(safeString: "XXXX"))
        XCTAssertNil(CBUUID(safeString: "ZZZZZZZZ"))
        XCTAssertNotNil(CBUUID(safeString: "FEFB"))
        XCTAssertNotNil(CBUUID(safeString: "FFF0"))
        XCTAssertNotNil(CBUUID(safeString: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"))
        XCTAssertEqual(CBUUID(safeString: "FEFB"), HeroTIOProfile.telitFEFB.serviceUUID)
    }

    func testXpulseDeviceHeuristic() {
        let xpulse = DiscoveredDashboard(id: UUID(), name: "HERO_ E327", rssi: -56, advertisedServiceUUIDs: ["FEFB"])
        let fefbOnly = DiscoveredDashboard(id: UUID(), name: "Dispositivo BLE", rssi: -60, advertisedServiceUUIDs: ["FEFB"])
        let generic = DiscoveredDashboard(id: UUID(), name: "AirPods", rssi: -55, advertisedServiceUUIDs: [])
        XCTAssertTrue(xpulse.isLikelyXpulseOrMoto)
        XCTAssertTrue(fefbOnly.isLikelyXpulseOrMoto)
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
        XCTAssertTrue(decoded.autoRerouteEnabled)
        XCTAssertTrue(decoded.showStraightWhenFar)
        XCTAssertTrue(decoded.showLockScreenNavigation)
        XCTAssertTrue(decoded.forwardWhatsAppNotifications)
        XCTAssertTrue(decoded.forwardWhatsAppBusinessNotifications)
        XCTAssertTrue(decoded.bleConfig.autoDiscoverAllServices)
        XCTAssertTrue(decoded.bleConfig.autoReconnect)
        XCTAssertEqual(decoded.bleConfig.protocolKind, .heroRideGuide)
        XCTAssertEqual(decoded.bleConfig.heroFrameMode, .extended191)
        XCTAssertEqual(decoded.bleConfig.creditsRxCharacteristicUUID, "")
        XCTAssertEqual(decoded.bleConfig.creditsTxCharacteristicUUID, "")
        XCTAssertNil(decoded.bleConfig.lastDeviceId)
    }

    func testGeometryRefinedManeuverInference() {
        XCTAssertEqual(ManeuverType.infer(from: "Da vuelta a la izquierda", turnAngleDegrees: -140), .sharpLeft)
        XCTAssertEqual(ManeuverType.infer(from: "Da vuelta a la derecha", turnAngleDegrees: 30), .slightRight)
        XCTAssertEqual(ManeuverType.infer(from: "Continúa por Calle 30", turnAngleDegrees: 5), .straight)
        XCTAssertEqual(ManeuverType.infer(from: "Mantente a la izquierda"), .keepLeft)
        XCTAssertEqual(ManeuverType.infer(from: "Manténgase a la derecha"), .keepRight)
        XCTAssertEqual(ManeuverType.infer(from: "Bifurcación hacia la izquierda"), .forkLeft)
        XCTAssertEqual(ManeuverType.infer(from: "Toma la rampa a la derecha"), .rampRight)
        XCTAssertEqual(ManeuverType.infer(from: "Incorpórate a la avenida"), .merge)
        XCTAssertEqual(ManeuverType.infer(from: "Giro en U a la derecha"), .uTurnRight)
        XCTAssertEqual(ManeuverType.glossaryOrder.count, 20)
    }

    func testNotificationAlertFrameEncodingAndCRC() {
        let encoder = TemplateDashboardEncoder()
        let alert = DashboardNotificationAlert(
            app: .whatsappBusiness,
            sender: "Cliente Bogotá",
            message: "Confirmo el pedido de hoy"
        )
        let bytes = Array(encoder.encodeNotificationAlert(alert))
        XCTAssertEqual(bytes[0], 0x58) // 'X'
        XCTAssertEqual(bytes[1], 0x4E) // 'N'
        XCTAssertEqual(bytes[2], 0x01)
        XCTAssertEqual(bytes[3], DashboardNotificationApp.whatsappBusiness.protocolCode)
        XCTAssertEqual(bytes[4], 0x01)
        let senderLen = Int(bytes[5])
        let msgLen = Int(bytes[6 + senderLen])
        XCTAssertEqual(bytes.count, 6 + senderLen + 1 + msgLen + 1)
        XCTAssertEqual(bytes.last, TemplateDashboardEncoder.crc8(Array(bytes.dropLast())))
    }

    @MainActor
    func testNotificationDeepLinkParsing() {
        let waURL = URL(string: "xpulserides://notify?app=whatsapp&from=Carlos&msg=Voy%20en%20camino")!
        let waAlert = NotificationBridgeService.parseAlert(from: waURL)
        XCTAssertEqual(waAlert?.app, .whatsapp)
        XCTAssertEqual(waAlert?.sender, "Carlos")
        XCTAssertEqual(waAlert?.message, "Voy en camino")

        let wabURL = URL(string: "xpulserides://notify?app=whatsapp_business&from=Tienda&msg=Listo")!
        let wabAlert = NotificationBridgeService.parseAlert(from: wabURL)
        XCTAssertEqual(wabAlert?.app, .whatsappBusiness)
        XCTAssertEqual(wabAlert?.sender, "Tienda")
        XCTAssertEqual(wabAlert?.message, "Listo")

        let invalidURL = URL(string: "https://example.com/notify?app=whatsapp")!
        XCTAssertNil(NotificationBridgeService.parseAlert(from: invalidURL))
    }
}
