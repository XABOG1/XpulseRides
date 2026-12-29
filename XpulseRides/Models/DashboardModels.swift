import Foundation

/// High-level state of the motorcycle BLE dashboard link.
enum DashboardConnectionState: Equatable, Sendable {
    case idle
    case bluetoothUnavailable(String)
    case scanning
    case connecting(String)
    case discoveringServices(String)
    case connected(deviceName: String, isSimulated: Bool)
    case disconnected(reason: String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var isSimulated: Bool {
        if case .connected(_, let simulated) = self { return simulated }
        return false
    }

    var statusLabel: String {
        switch self {
        case .idle: return "Tablero desconectado"
        case .bluetoothUnavailable(let msg): return msg
        case .scanning: return "Buscando tablero..."
        case .connecting(let name): return "Conectando a \(name)..."
        case .discoveringServices: return "Verificando perfil BLE..."
        case .connected(let name, let simulated):
            return simulated ? "Simulador activo" : "Conectado: \(name)"
        case .disconnected(let reason): return reason
        }
    }
}

/// Discovered BLE peripheral summary shown in the scanner list.
struct DiscoveredDashboard: Identifiable, Hashable, Sendable {
    let id: UUID
    let name: String
    let rssi: Int
    let advertisedServiceUUIDs: [String]
}

/// Turn-by-turn navigation snapshot sent to the motorcycle dashboard adapter.
struct DashboardTurnPayload: Equatable, Sendable {
    var maneuver: ManeuverType
    var distanceToTurnMeters: Int
    var remainingDistanceMeters: Int
    var etaSeconds: Int
    var roadName: String
    var currentSpeedKmh: Int
    var isNavigating: Bool

    static let idle = DashboardTurnPayload(
        maneuver: .straight,
        distanceToTurnMeters: 0,
        remainingDistanceMeters: 0,
        etaSeconds: 0,
        roadName: "Listo para rodar",
        currentSpeedKmh: 0,
        isNavigating: false
    )
}

/// User-editable GATT profile configuration so any compatible BLE dashboard protocol can be plugged in.
struct BLEProtocolConfig: Codable, Equatable, Sendable {
    var serviceUUID: String
    var txCharacteristicUUID: String
    var notifyCharacteristicUUID: String
    var requireServiceFilterDuringScan: Bool

    /// Placeholder UUIDs — replace with your own dashboard's documented GATT UUIDs.
    static let template = BLEProtocolConfig(
        serviceUUID: "0000FFF0-0000-1000-8000-00805F9B34FB",
        txCharacteristicUUID: "0000FFF1-0000-1000-8000-00805F9B34FB",
        notifyCharacteristicUUID: "0000FFF2-0000-1000-8000-00805F9B34FB",
        requireServiceFilterDuringScan: false
    )
}
