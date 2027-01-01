import Foundation

/// Abstraction for serializing navigation payloads into BLE frames for a motorcycle dashboard.
/// Implement your own encoder matching your hardware's documented specification.
protocol DashboardFrameEncoder: Sendable {
    var protocolName: String { get }
    func encode(_ payload: DashboardTurnPayload) -> Data
}

/// Original generic binary frame encoder ("XR" v1) suitable for custom BLE receivers or testing.
/// Packet layout:
/// [0..1] Magic bytes: 0x58 ('X'), 0x52 ('R')
/// [2]    Protocol version: 0x01
/// [3]    Flags: bit 0 = isNavigating
/// [4]    Maneuver code (0..10)
/// [5..6] Distance to next turn in meters (big-endian UInt16, clamped to 65535)
/// [7..8] Remaining distance in hectometers (big-endian UInt16, clamped to 65535)
/// [9]    Current speed in km/h (UInt8, clamped to 255)
/// [10]   UTF-8 road label byte length (0..24)
/// [11..] UTF-8 road label bytes
/// [last] CRC-8 checksum (polynomial 0x07) over all preceding bytes
struct TemplateDashboardEncoder: DashboardFrameEncoder {
    let protocolName = "Xpulse Rides Generic BLE v1"

    func encode(_ payload: DashboardTurnPayload) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(36)

        // Header
        bytes.append(0x58) // 'X'
        bytes.append(0x52) // 'R'
        bytes.append(0x01) // Version 1

        // Flags
        let flags: UInt8 = payload.isNavigating ? 0x01 : 0x00
        bytes.append(flags)

        // Maneuver code
        bytes.append(maneuverCode(for: payload.maneuver))

        // Distance to turn (meters, UInt16 BE)
        let turnDist = UInt16(clamping: max(0, payload.distanceToTurnMeters))
        bytes.append(UInt8((turnDist >> 8) & 0xFF))
        bytes.append(UInt8(turnDist & 0xFF))

        // Remaining distance (100m units, UInt16 BE)
        let remainingHm = UInt16(clamping: max(0, payload.remainingDistanceMeters / 100))
        bytes.append(UInt8((remainingHm >> 8) & 0xFF))
        bytes.append(UInt8(remainingHm & 0xFF))

        // Speed (km/h, UInt8)
        bytes.append(UInt8(clamping: max(0, payload.currentSpeedKmh)))

        // Truncated UTF-8 road label (max 24 bytes without splitting characters)
        let labelBytes = truncateUTF8(payload.roadName, maxBytes: 24)
        bytes.append(UInt8(labelBytes.count))
        bytes.append(contentsOf: labelBytes)

        // CRC-8 checksum
        bytes.append(Self.crc8(bytes))

        return Data(bytes)
    }

    func encodeNotificationAlert(_ alert: DashboardNotificationAlert) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(72)

        // Header "XN" v1
        bytes.append(0x58) // 'X'
        bytes.append(0x4E) // 'N'
        bytes.append(0x01) // Version 1
        bytes.append(alert.app.protocolCode)
        bytes.append(0x01) // Active alert flag

        let senderBytes = truncateUTF8(alert.sender.isEmpty ? alert.app.displayName : alert.sender, maxBytes: 24)
        bytes.append(UInt8(senderBytes.count))
        bytes.append(contentsOf: senderBytes)

        let msgBytes = truncateUTF8(alert.message, maxBytes: 40)
        bytes.append(UInt8(msgBytes.count))
        bytes.append(contentsOf: msgBytes)

        bytes.append(Self.crc8(bytes))
        return Data(bytes)
    }

    private func maneuverCode(for maneuver: ManeuverType) -> UInt8 {
        switch maneuver {
        case .depart: return 0
        case .straight, .merge: return 1
        case .slightLeft, .forkLeft, .keepLeft: return 2
        case .left, .rampLeft: return 3
        case .sharpLeft: return 4
        case .slightRight, .forkRight, .keepRight: return 5
        case .right, .rampRight: return 6
        case .sharpRight: return 7
        case .uTurn, .uTurnLeft, .uTurnRight: return 8
        case .roundabout, .roundaboutLeft, .roundaboutRight: return 9
        case .arrive: return 10
        case .reroute: return 11
        }
    }

    private func truncateUTF8(_ text: String, maxBytes: Int) -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(maxBytes)
        for char in text {
            let encoded = Array(String(char).utf8)
            if result.count + encoded.count > maxBytes {
                break
            }
            result.append(contentsOf: encoded)
        }
        return result
    }

    static func crc8(_ bytes: [UInt8]) -> UInt8 {
        var crc: UInt8 = 0x00
        for byte in bytes {
            crc ^= byte
            for _ in 0..<8 {
                if (crc & 0x80) != 0 {
                    crc = (crc << 1) ^ 0x07
                } else {
                    crc <<= 1
                }
            }
        }
        return crc
    }
}

/// Hero RideGuide ASCII frame encoder for Telit Terminal I/O (`FEFB`) and newer Hero (`E837D9A2`)
/// motorcycle consoles (Xpulse 200 / 200 4V / Xpulse 210 / Xtreme 125R).
///
/// Frames are wrapped in LF bytes: `0x0A + ASCII body + 0x0A`.
/// Supports all 20 symbols from the Hero RideGuide "Glosario de Símbolos" and the 5 packet layouts
/// used across Hero App 10.0.8 and 10.1.07 (`extended191`, `short191`, `legacy24`, `legacy19`, `legacy18`).
struct HeroRideGuideEncoder: DashboardFrameEncoder {
    static let nearTurnThresholdMeters = 200

    let frameMode: HeroNavigationFrameMode
    let useNearTurnLowercase: Bool
    let riderName: String

    var protocolName: String {
        "Hero RideGuide (\(frameMode.shortTitle))"
    }

    init(
        frameMode: HeroNavigationFrameMode = .extended191,
        useNearTurnLowercase: Bool = false,
        riderName: String = "XpulseRides"
    ) {
        self.frameMode = frameMode
        self.useNearTurnLowercase = useNearTurnLowercase
        self.riderName = riderName
    }

    func encode(_ payload: DashboardTurnPayload) -> Data {
        guard payload.isNavigating else {
            return phoneStatusFrame(batteryPercent: 80, networkLevel: 2, riderName: riderName)
        }
        return navigationFrame(payload)
    }

    func navigationFrame(_ payload: DashboardTurnPayload) -> Data {
        let baseLetter = Self.turnLetter(for: payload.maneuver)
        let isZeroDistance = (payload.maneuver == .arrive) || (payload.maneuver == .reroute)
        let turnChar: Character
        if useNearTurnLowercase,
           frameMode == .extended191,
           !isZeroDistance,
           payload.maneuver != .straight,
           payload.maneuver != .depart,
           payload.distanceToTurnMeters < Self.nearTurnThresholdMeters {
            turnChar = Character(baseLetter.lowercased())
        } else {
            turnChar = baseLetter
        }

        let (distStr, distUnit) = isZeroDistance
            ? ("00000", "1")
            : Self.formatStepDistance(meters: payload.distanceToTurnMeters)

        let roundabout = String(format: "%02d", min(max(payload.roundaboutExit, 0), 99))
        let gpsLostChar = payload.isGPSLost ? "1" : "0"
        let arrival = payload.arrivalDate ?? Date().addingTimeInterval(TimeInterval(max(0, payload.etaSeconds)))
        let etaUpper = Self.formatClock(date: arrival, lowercase: false)
        let etaLower = Self.formatClock(date: arrival, lowercase: true)
        let time6 = Self.formatRemainingTime6(seconds: payload.etaSeconds)

        let body: String
        switch frameMode {
        case .extended191:
            let (remDist, remUnit) = Self.formatRemainingDistance(meters: payload.remainingDistanceMeters)
            let road = Self.sanitizeRoadName(payload.roadName)
            body = "1\(turnChar)\(distStr)\(distUnit)\(etaLower)\(roundabout)\(gpsLostChar)\(remDist)\(remUnit)~~~~~04\(road)"

        case .short191:
            body = "1\(turnChar)\(distStr)\(distUnit)\(etaUpper)\(roundabout)\(gpsLostChar)"

        case .legacy24:
            body = "1\(turnChar)\(distStr)\(distUnit)\(time6)\(roundabout)\(gpsLostChar)\(etaUpper)"

        case .legacy19:
            body = "1\(turnChar)\(distStr)\(distUnit)\(time6)\(roundabout)\(gpsLostChar)"

        case .legacy18:
            body = "1\(turnChar)\(distStr)\(distUnit)\(time6)\(roundabout)"
        }

        return Self.wrapFrame(body)
    }

    /// "Navigation cancelled" frame (`G` with zeroed distance and blank clock) matching Hero RideGuide.
    func cancelledFrame() -> Data {
        let body: String
        switch frameMode {
        case .extended191:
            body = "1G00000100a00m000000001~~~~~04~~~~~~~~~~~~~~~~~~"
        case .short191:
            body = "1G00000100A00M000"
        case .legacy24:
            body = "1G00000100M00S00000A00M"
        case .legacy19:
            body = "1G00000100M00S000"
        case .legacy18:
            body = "1G00000100M00S00"
        }
        return Self.wrapFrame(body)
    }

    /// Opcode `3` phone status frame: `\n3<batteryBucket><networkLevel><riderName>\n`.
    func phoneStatusFrame(batteryPercent: Int, networkLevel: Int = 2, riderName: String? = nil) -> Data {
        let bucket = Self.batteryBucket(percent: batteryPercent)
        let net = min(max(networkLevel, 0), 4)
        let cleanName = Self.sanitizeName(riderName ?? self.riderName, maxLength: 15)
        return Self.wrapFrame("3\(bucket)\(net)\(cleanName)")
    }

    /// Opcode `33` compact navigation status variant (`\n33\n`).
    func navigationStatusFrame() -> Data {
        Self.wrapFrame("33")
    }

    /// Wraps an ASCII body in LF delimiters (`0x0A ... 0x0A`) using lossless ASCII/ISO-Latin-1 encoding.
    static func wrapFrame(_ body: String) -> Data {
        var bytes: [UInt8] = [0x0A]
        bytes.reserveCapacity(body.utf8.count + 2)
        for scalar in body.unicodeScalars {
            bytes.append(scalar.value <= 0x7F ? UInt8(scalar.value) : 0x20)
        }
        bytes.append(0x0A)
        return Data(bytes)
    }

    /// Maps every symbol in the Hero RideGuide glossary ("Glosario de Símbolos") to its cluster icon letter.
    static func turnLetter(for maneuver: ManeuverType) -> Character {
        switch maneuver {
        case .arrive:          return "H" // Destino Alcanzado
        case .forkLeft:        return "Q" // Bifurcación Hacia La Izquierda
        case .forkRight:       return "R" // Bifurcación Hacia La Derecha
        case .keepLeft:        return "Z" // Manténgase A La Izquierda
        case .keepRight:       return "X" // Manténgase A La Derecha
        case .merge:           return "G" // Unirse
        case .rampLeft:        return "K" // Rampa A La Izquierda
        case .rampRight:       return "L" // Derecho De Rampa
        case .roundaboutLeft:  return "U" // Rotonda A La Izquierda
        case .roundaboutRight: return "N" // Rotonda A La Derecha (etiquetada "Rampa A La Derecha" en Hero ES)
        case .roundabout:      return "V" // Rotonda
        case .straight:        return "G" // Recto
        case .depart:          return "G" // Inicio / Recto
        case .left:            return "I" // Girar A La Izquierda
        case .right:           return "J" // Girar A La Derecha
        case .sharpLeft:       return "E" // Gire A La Izquierda (cerrado)
        case .sharpRight:      return "F" // Gire A La Derecha (cerrado)
        case .slightLeft:      return "C" // Gire Ligeramente A La Izquierda
        case .slightRight:     return "D" // Gire Ligeramente A La Derecha
        case .uTurn:           return "O" // Giro En U
        case .uTurnLeft:       return "O" // Giro En U A La Izquierda
        case .uTurnRight:      return "P" // Giro En U A La Derecha
        case .reroute:         return "B" // Sentido Equivocado / Reroute
        }
    }

    /// Formats distance to next turn as 5 zero-padded chars + unit (`1` = meters, `k` = km), matching RideGuide rounding steps.
    /// No trailing spaces are appended because Hero Xpulse 200 LCD firmware renders `0x20` as `0` (turning `"0160 "` into `1600m`).
    /// Example: `50` -> `("00050", "1")`, `160` -> `("00160", "1")`, `1240` -> `("001.2", "k")`, `12000` -> `("00012", "k")`.
    static func formatStepDistance(meters: Int) -> (String, String) {
        let m = min(max(meters, 0), 9_999_000)
        if m == 0 {
            return ("00000", "1")
        }
        if m >= 975 {
            let kmText = formatKilometers(m)
            return (leftPadZero(kmText, width: 5), "k")
        }
        let step = m <= 100 ? 5 : (m <= 300 ? 10 : 50)
        let rounded = max(Int((Double(m) / Double(step)).rounded()) * step, step)
        return (String(format: "%05d", rounded), "1")
    }

    /// Formats remaining trip distance as 5 chars + unit (`1` = meters, `k` = km).
    /// Example: `500` -> `("00500", "1")`, `9400` -> `("009.4", "k")`, `12000` -> `("00012", "k")`.
    static func formatRemainingDistance(meters: Int) -> (String, String) {
        let m = min(max(meters, 0), 9_999_000)
        if m <= 999 {
            return (String(format: "%05d", m), "1")
        }
        let kmText = formatKilometers(m)
        return (leftPadZero(kmText, width: 5), "k")
    }

    private static func formatKilometers(_ meters: Int) -> String {
        let km = Double(meters) / 1000.0
        if meters > 9500 {
            return String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), km.rounded(.toNearestOrEven))
        }
        let tenths = Int((km * 10.0).rounded(.toNearestOrEven))
        if tenths % 10 == 0 {
            return "\(tenths / 10)"
        }
        return "\(tenths / 10).\(tenths % 10)"
    }

    /// Formats 12-hour ETA clock: `08p15m` (lowercase extended) or `08P15M` (uppercase short/legacy).
    static func formatClock(date: Date, lowercase: Bool, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let h24 = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let h12: Int
        if h24 == 0 {
            h12 = 12
        } else if h24 <= 12 {
            h12 = h24
        } else {
            h12 = h24 - 12
        }
        let ampm = h24 >= 12 ? (lowercase ? "p" : "P") : (lowercase ? "a" : "A")
        let suffix = lowercase ? "m" : "M"
        return String(format: "%02d%@%02d%@", h12, ampm, minute, suffix)
    }

    /// Formats remaining duration as `05M30S` or `01H20M` for legacy `app_type` 18/19/24 frames.
    static func formatRemainingTime6(seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 {
            let hours = min(99, s / 3600)
            let mins = (s % 3600) / 60
            return String(format: "%02dH%02dM", hours, mins)
        }
        let mins = s / 60
        let secs = s % 60
        return String(format: "%02dM%02dS", mins, secs)
    }

    /// Sanitizes road names strictly to ASCII letters, digits, space, `.`, `,`, `-` (never `/`, which resets Hero clusters)
    /// and right-pads with `~` to exactly 18 characters.
    static func sanitizeRoadName(_ name: String) -> String {
        let folded = name.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        var clean = ""
        clean.reserveCapacity(folded.count)
        for scalar in folded.unicodeScalars {
            let v = scalar.value
            let isAlnum = (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
            let isAllowedPunct = (v == 46 || v == 44 || v == 45) // '.', ',', '-'
            clean.append((isAlnum || isAllowedPunct) ? Character(scalar) : " ")
        }
        let collapsed = clean
            .split(whereSeparator: { $0 == " " })
            .joined(separator: " ")
        let truncated = String(collapsed.prefix(18)).trimmingCharacters(in: .whitespaces)
        return truncated + String(repeating: "~", count: max(0, 18 - truncated.count))
    }

    /// Sanitizes rider names for opcode `3` frames (`[A-Za-z0-9 ]`, max 15 chars).
    static func sanitizeName(_ name: String, maxLength: Int) -> String {
        let folded = name.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        var clean = ""
        for scalar in folded.unicodeScalars {
            let v = scalar.value
            let isAlnumOrSpace = (v == 32) || (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
            if isAlnumOrSpace {
                clean.append(Character(scalar))
            }
        }
        let trimmed = clean.trimmingCharacters(in: .whitespaces)
        let final = trimmed.isEmpty ? "XpulseRides" : trimmed
        return String(final.prefix(maxLength))
    }

    /// Battery percentage -> Hero RideGuide 5-level bucket (`0` = low battery alert, `4` = full).
    static func batteryBucket(percent: Int) -> Int {
        switch percent {
        case ...20: return 0
        case 21...39: return 1
        case 40...59: return 2
        case 60...79: return 3
        default: return 4
        }
    }

    private static func leftPadZero(_ text: String, width: Int) -> String {
        if text.count >= width {
            return String(text.prefix(width))
        }
        return String(repeating: "0", count: width - text.count) + text
    }
}
