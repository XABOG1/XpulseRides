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
        case .scanning: return "Buscando Xpulse / tablero..."
        case .connecting(let name): return "Conectando a \(name)..."
        case .discoveringServices: return "Leyendo servicios BLE..."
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
    let isAlreadyPaired: Bool

    init(
        id: UUID,
        name: String,
        rssi: Int,
        advertisedServiceUUIDs: [String],
        isAlreadyPaired: Bool = false
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.advertisedServiceUUIDs = advertisedServiceUUIDs
        self.isAlreadyPaired = isAlreadyPaired
    }

    /// Heuristic highlighting devices likely belonging to a Hero Xpulse 200 or motorcycle HUD.
    var isLikelyXpulseOrMoto: Bool {
        let lower = name.lowercased()
        let keywords = ["xpulse", "hero", "hmcl", "xtreme", "ride", "dash", "cluster", "moto", "hud", "nav", "uart", "esp32"]
        return keywords.contains { lower.contains($0) }
    }
}

/// Discovered GATT characteristic exposed by the connected motorcycle/dashboard for inspection & assignment.
struct DiscoveredGATTCharacteristic: Identifiable, Hashable, Sendable {
    var id: String { "\(serviceUUID)|\(characteristicUUID)" }
    let serviceUUID: String
    let characteristicUUID: String
    let canWrite: Bool
    let canWriteWithoutResponse: Bool
    let canNotify: Bool
    let canIndicate: Bool
    let canRead: Bool

    var isWritable: Bool { canWrite || canWriteWithoutResponse }
    var isNotifiable: Bool { canNotify || canIndicate }

    var propertiesSummary: String {
        var parts: [String] = []
        if canWrite { parts.append("Write") }
        if canWriteWithoutResponse { parts.append("WriteNoResp") }
        if canNotify { parts.append("Notify") }
        if canIndicate { parts.append("Indicate") }
        if canRead { parts.append("Read") }
        return parts.isEmpty ? "Sin propiedades" : parts.joined(separator: " · ")
    }
}

/// Built-in BLE profile presets.
enum BLEProtocolPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case xpulse200Auto
    case genericXR
    case nordicUART

    var id: String { rawValue }

    var title: String {
        switch self {
        case .xpulse200Auto: return "Xpulse 200 (Auto-detección GATT)"
        case .genericXR: return "Genérico / ESP32 (XR v1)"
        case .nordicUART: return "Nordic UART (NUS)"
        }
    }

    var config: BLEProtocolConfig {
        switch self {
        case .xpulse200Auto:
            return .xpulse200Default
        case .genericXR:
            return .template
        case .nordicUART:
            return BLEProtocolConfig(
                serviceUUID: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E",
                txCharacteristicUUID: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E",
                notifyCharacteristicUUID: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E",
                requireServiceFilterDuringScan: false,
                autoDiscoverAllServices: true,
                autoReconnect: true
            )
        }
    }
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

/// User-editable GATT profile configuration so the app can pair with a Hero Xpulse 200
/// (via auto-discovery and manual characteristic selection) or any compatible BLE dashboard.
struct BLEProtocolConfig: Codable, Equatable, Sendable {
    var serviceUUID: String
    var txCharacteristicUUID: String
    var notifyCharacteristicUUID: String
    var requireServiceFilterDuringScan: Bool
    var autoDiscoverAllServices: Bool
    var autoReconnect: Bool
    var lastDeviceId: String?
    var lastDeviceName: String?

    /// Default Xpulse 200 discovery profile: scans without service filtering and inspects all GATT services
    /// so the rider can pair directly and assign the motorcycle's real TX/Notify UUIDs from the Moto tab.
    static let xpulse200Default = BLEProtocolConfig(
        serviceUUID: "",
        txCharacteristicUUID: "",
        notifyCharacteristicUUID: "",
        requireServiceFilterDuringScan: false,
        autoDiscoverAllServices: true,
        autoReconnect: true,
        lastDeviceId: nil,
        lastDeviceName: nil
    )

    /// Generic template UUIDs for custom ESP32 / XR v1 receivers.
    static let template = BLEProtocolConfig(
        serviceUUID: "0000FFF0-0000-1000-8000-00805F9B34FB",
        txCharacteristicUUID: "0000FFF1-0000-1000-8000-00805F9B34FB",
        notifyCharacteristicUUID: "0000FFF2-0000-1000-8000-00805F9B34FB",
        requireServiceFilterDuringScan: false,
        autoDiscoverAllServices: true,
        autoReconnect: true,
        lastDeviceId: nil,
        lastDeviceName: nil
    )

    init(
        serviceUUID: String,
        txCharacteristicUUID: String,
        notifyCharacteristicUUID: String,
        requireServiceFilterDuringScan: Bool,
        autoDiscoverAllServices: Bool = true,
        autoReconnect: Bool = true,
        lastDeviceId: String? = nil,
        lastDeviceName: String? = nil
    ) {
        self.serviceUUID = serviceUUID
        self.txCharacteristicUUID = txCharacteristicUUID
        self.notifyCharacteristicUUID = notifyCharacteristicUUID
        self.requireServiceFilterDuringScan = requireServiceFilterDuringScan
        self.autoDiscoverAllServices = autoDiscoverAllServices
        self.autoReconnect = autoReconnect
        self.lastDeviceId = lastDeviceId
        self.lastDeviceName = lastDeviceName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        serviceUUID = try container.decodeIfPresent(String.self, forKey: .serviceUUID) ?? ""
        txCharacteristicUUID = try container.decodeIfPresent(String.self, forKey: .txCharacteristicUUID) ?? ""
        notifyCharacteristicUUID = try container.decodeIfPresent(String.self, forKey: .notifyCharacteristicUUID) ?? ""
        requireServiceFilterDuringScan = try container.decodeIfPresent(Bool.self, forKey: .requireServiceFilterDuringScan) ?? false
        autoDiscoverAllServices = try container.decodeIfPresent(Bool.self, forKey: .autoDiscoverAllServices) ?? true
        autoReconnect = try container.decodeIfPresent(Bool.self, forKey: .autoReconnect) ?? true
        lastDeviceId = try container.decodeIfPresent(String.self, forKey: .lastDeviceId)
        lastDeviceName = try container.decodeIfPresent(String.self, forKey: .lastDeviceName)
    }
}
