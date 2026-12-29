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

    private func maneuverCode(for maneuver: ManeuverType) -> UInt8 {
        switch maneuver {
        case .depart: return 0
        case .straight: return 1
        case .slightLeft: return 2
        case .left: return 3
        case .sharpLeft: return 4
        case .slightRight: return 5
        case .right: return 6
        case .sharpRight: return 7
        case .uTurn: return 8
        case .roundabout: return 9
        case .arrive: return 10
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
