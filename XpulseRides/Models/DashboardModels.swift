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
        let keywords = ["xpulse", "hero", "hmcl", "xtreme", "ride", "dash", "cluster", "moto", "hud", "nav", "uart", "esp32", "jau02", "mdl01"]
        if keywords.contains(where: { lower.contains($0) }) {
            return true
        }
        return advertisedServiceUUIDs.contains { uuid in
            let upper = uuid.uppercased()
            return upper == "FEFB"
                || upper.contains("0000FEFB")
                || upper.contains("E837D9A2")
        }
    }
}

/// High-level state of the Hero RideGuide Telit TIO handshake.
enum HeroTIOHandshakeState: Equatable, Sendable {
    case inactive
    case enablingCreditsIndicate
    case enablingDataNotify
    case grantingInitialCredits
    case awaitingPairing(String)
    case ready
    case failed(String)

    var label: String {
        switch self {
        case .inactive: return "Inactivo"
        case .enablingCreditsIndicate: return "Activando canal de créditos (Indicate)..."
        case .enablingDataNotify: return "Activando canal de datos (Notify)..."
        case .grantingInitialCredits: return "Iniciando enlace TIO / emparejamiento..."
        case .awaitingPairing(let msg): return msg
        case .ready: return "Enlace Hero RideGuide listo"
        case .failed(let msg): return msg
        }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// Active wire protocol family used to serialize navigation payloads.
enum DashboardProtocolKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case heroRideGuide
    case genericXR

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heroRideGuide: return "Hero RideGuide (ASCII / TIO)"
        case .genericXR: return "Genérico / ESP32 (XR v1)"
        }
    }
}

/// Hero RideGuide navigation packet layouts seen across Hero app versions (10.0.8 / 10.1.07).
enum HeroNavigationFrameMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case extended191
    case short191
    case legacy24
    case legacy19
    case legacy18

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .extended191: return "191 Ext"
        case .short191: return "191 Corto"
        case .legacy24: return "24 ETA"
        case .legacy19: return "19 GPS"
        case .legacy18: return "18 Básico"
        }
    }

    var title: String {
        switch self {
        case .extended191: return "app_type 191 Extendido (48 B, Xpulse 210 / CFM)"
        case .short191: return "app_type 191 Corto (17 B, RideGuide estándar)"
        case .legacy24: return "app_type 24 Legacy (tiempo + GPS + ETA)"
        case .legacy19: return "app_type 19 Legacy (tiempo + GPS)"
        case .legacy18: return "app_type 18 Legacy (básico)"
        }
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
    case heroTelitFEFB
    case heroXpulse210E837
    case genericXR
    case nordicUART

    var id: String { rawValue }

    var title: String {
        switch self {
        case .xpulse200Auto: return "Hero Xpulse 200 / RideGuide (Auto FEFB/E837)"
        case .heroTelitFEFB: return "Hero RideGuide Telit (FEFB)"
        case .heroXpulse210E837: return "Hero RideGuide Nuevo (E837D9A2)"
        case .genericXR: return "Genérico / ESP32 (XR v1)"
        case .nordicUART: return "Nordic UART (NUS / XR v1)"
        }
    }

    var config: BLEProtocolConfig {
        switch self {
        case .xpulse200Auto:
            return .xpulse200Default
        case .heroTelitFEFB:
            return BLEProtocolConfig(
                serviceUUID: "0000FEFB-0000-1000-8000-00805F9B34FB",
                txCharacteristicUUID: "00000001-0000-1000-8000-008025000000",
                notifyCharacteristicUUID: "00000002-0000-1000-8000-008025000000",
                creditsRxCharacteristicUUID: "00000003-0000-1000-8000-008025000000",
                creditsTxCharacteristicUUID: "00000004-0000-1000-8000-008025000000",
                requireServiceFilterDuringScan: false,
                autoDiscoverAllServices: true,
                autoReconnect: true,
                protocolKind: .heroRideGuide,
                heroFrameMode: .extended191
            )
        case .heroXpulse210E837:
            return BLEProtocolConfig(
                serviceUUID: "E837D9A2-9C49-4493-9547-8E6918A59CA8",
                txCharacteristicUUID: "64AECB40-849A-44F1-934F-ADDC4B316423",
                notifyCharacteristicUUID: "B792A4BB-DB87-436A-9066-DB63C5FB3F00",
                creditsRxCharacteristicUUID: "F535DD6E-7975-4ABD-9719-491E38A81179",
                creditsTxCharacteristicUUID: "36E8614B-2DED-45C1-9AD3-C9F59A01F21E",
                requireServiceFilterDuringScan: false,
                autoDiscoverAllServices: true,
                autoReconnect: true,
                protocolKind: .heroRideGuide,
                heroFrameMode: .extended191
            )
        case .genericXR:
            return .template
        case .nordicUART:
            return BLEProtocolConfig(
                serviceUUID: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E",
                txCharacteristicUUID: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E",
                notifyCharacteristicUUID: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E",
                requireServiceFilterDuringScan: false,
                autoDiscoverAllServices: true,
                autoReconnect: true,
                protocolKind: .genericXR
            )
        }
    }
}

/// Supported phone notification apps that can be forwarded to compatible BLE dashboards.
enum DashboardNotificationApp: String, Codable, CaseIterable, Identifiable, Sendable {
    case whatsapp
    case whatsappBusiness
    case call
    case generic

    var id: String { rawValue }

    var protocolCode: UInt8 {
        switch self {
        case .whatsapp: return 1
        case .whatsappBusiness: return 2
        case .call: return 3
        case .generic: return 4
        }
    }

    var displayName: String {
        switch self {
        case .whatsapp: return "WhatsApp"
        case .whatsappBusiness: return "WhatsApp Business"
        case .call: return "Llamada"
        case .generic: return "Notificación"
        }
    }

    var bundleIdentifier: String? {
        switch self {
        case .whatsapp: return "net.whatsapp.WhatsApp"
        case .whatsappBusiness: return "net.whatsapp.WhatsAppSMB"
        case .call, .generic: return nil
        }
    }

    var systemImage: String {
        switch self {
        case .whatsapp, .whatsappBusiness: return "message.badge.filled.fill"
        case .call: return "phone.fill"
        case .generic: return "bell.badge.fill"
        }
    }
}

/// Phone notification alert payload dispatched to custom BLE receivers and shown on the HUD preview / Live Activity.
struct DashboardNotificationAlert: Equatable, Identifiable, Sendable {
    let id: UUID
    var app: DashboardNotificationApp
    var sender: String
    var message: String
    var timestamp: Date

    init(
        id: UUID = UUID(),
        app: DashboardNotificationApp,
        sender: String,
        message: String = "",
        timestamp: Date = Date()
    ) {
        self.id = id
        self.app = app
        self.sender = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        self.message = message.trimmingCharacters(in: .whitespacesAndNewlines)
        self.timestamp = timestamp
    }

    var compactSummary: String {
        if !sender.isEmpty && !message.isEmpty {
            return "\(sender): \(message)"
        }
        if !sender.isEmpty {
            return sender
        }
        if !message.isEmpty {
            return message
        }
        return "Nuevo mensaje"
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
    var roundaboutExit: Int = 0
    var isGPSLost: Bool = false
    var arrivalDate: Date? = nil
    var notificationAlert: DashboardNotificationAlert? = nil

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

/// User-editable GATT profile configuration supporting Hero RideGuide (Telit FEFB & E837D9A2)
/// with automatic credit-based TIO handshake, as well as generic XR v1 BLE dashboards.
struct BLEProtocolConfig: Codable, Equatable, Sendable {
    var serviceUUID: String
    var txCharacteristicUUID: String
    var notifyCharacteristicUUID: String
    var creditsRxCharacteristicUUID: String
    var creditsTxCharacteristicUUID: String
    var requireServiceFilterDuringScan: Bool
    var autoDiscoverAllServices: Bool
    var autoReconnect: Bool
    var protocolKind: DashboardProtocolKind
    var heroFrameMode: HeroNavigationFrameMode
    var heroUseNearTurnLowercase: Bool
    var heroRiderName: String
    var lastDeviceId: String?
    var lastDeviceName: String?

    /// Default Xpulse 200 discovery profile: scans without service filtering, auto-detects Hero TIO
    /// (`FEFB` or `E837D9A2`), executes the credit handshake, and streams Hero RideGuide frames.
    static let xpulse200Default = BLEProtocolConfig(
        serviceUUID: "",
        txCharacteristicUUID: "",
        notifyCharacteristicUUID: "",
        creditsRxCharacteristicUUID: "",
        creditsTxCharacteristicUUID: "",
        requireServiceFilterDuringScan: false,
        autoDiscoverAllServices: true,
        autoReconnect: true,
        protocolKind: .heroRideGuide,
        heroFrameMode: .extended191,
        heroUseNearTurnLowercase: false,
        heroRiderName: "XpulseRides",
        lastDeviceId: nil,
        lastDeviceName: nil
    )

    /// Generic template UUIDs for custom ESP32 / XR v1 receivers.
    static let template = BLEProtocolConfig(
        serviceUUID: "0000FFF0-0000-1000-8000-00805F9B34FB",
        txCharacteristicUUID: "0000FFF1-0000-1000-8000-00805F9B34FB",
        notifyCharacteristicUUID: "0000FFF2-0000-1000-8000-00805F9B34FB",
        creditsRxCharacteristicUUID: "",
        creditsTxCharacteristicUUID: "",
        requireServiceFilterDuringScan: false,
        autoDiscoverAllServices: true,
        autoReconnect: true,
        protocolKind: .genericXR,
        heroFrameMode: .extended191,
        heroUseNearTurnLowercase: false,
        heroRiderName: "XpulseRides",
        lastDeviceId: nil,
        lastDeviceName: nil
    )

    init(
        serviceUUID: String,
        txCharacteristicUUID: String,
        notifyCharacteristicUUID: String,
        creditsRxCharacteristicUUID: String = "",
        creditsTxCharacteristicUUID: String = "",
        requireServiceFilterDuringScan: Bool,
        autoDiscoverAllServices: Bool = true,
        autoReconnect: Bool = true,
        protocolKind: DashboardProtocolKind = .heroRideGuide,
        heroFrameMode: HeroNavigationFrameMode = .extended191,
        heroUseNearTurnLowercase: Bool = false,
        heroRiderName: String = "XpulseRides",
        lastDeviceId: String? = nil,
        lastDeviceName: String? = nil
    ) {
        self.serviceUUID = serviceUUID
        self.txCharacteristicUUID = txCharacteristicUUID
        self.notifyCharacteristicUUID = notifyCharacteristicUUID
        self.creditsRxCharacteristicUUID = creditsRxCharacteristicUUID
        self.creditsTxCharacteristicUUID = creditsTxCharacteristicUUID
        self.requireServiceFilterDuringScan = requireServiceFilterDuringScan
        self.autoDiscoverAllServices = autoDiscoverAllServices
        self.autoReconnect = autoReconnect
        self.protocolKind = protocolKind
        self.heroFrameMode = heroFrameMode
        self.heroUseNearTurnLowercase = heroUseNearTurnLowercase
        self.heroRiderName = heroRiderName
        self.lastDeviceId = lastDeviceId
        self.lastDeviceName = lastDeviceName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        serviceUUID = try container.decodeIfPresent(String.self, forKey: .serviceUUID) ?? ""
        txCharacteristicUUID = try container.decodeIfPresent(String.self, forKey: .txCharacteristicUUID) ?? ""
        notifyCharacteristicUUID = try container.decodeIfPresent(String.self, forKey: .notifyCharacteristicUUID) ?? ""
        creditsRxCharacteristicUUID = try container.decodeIfPresent(String.self, forKey: .creditsRxCharacteristicUUID) ?? ""
        creditsTxCharacteristicUUID = try container.decodeIfPresent(String.self, forKey: .creditsTxCharacteristicUUID) ?? ""
        requireServiceFilterDuringScan = try container.decodeIfPresent(Bool.self, forKey: .requireServiceFilterDuringScan) ?? false
        autoDiscoverAllServices = try container.decodeIfPresent(Bool.self, forKey: .autoDiscoverAllServices) ?? true
        autoReconnect = try container.decodeIfPresent(Bool.self, forKey: .autoReconnect) ?? true
        protocolKind = try container.decodeIfPresent(DashboardProtocolKind.self, forKey: .protocolKind) ?? .heroRideGuide
        heroFrameMode = try container.decodeIfPresent(HeroNavigationFrameMode.self, forKey: .heroFrameMode) ?? .extended191
        heroUseNearTurnLowercase = try container.decodeIfPresent(Bool.self, forKey: .heroUseNearTurnLowercase) ?? false
        heroRiderName = try container.decodeIfPresent(String.self, forKey: .heroRiderName) ?? "XpulseRides"
        lastDeviceId = try container.decodeIfPresent(String.self, forKey: .lastDeviceId)
        lastDeviceName = try container.decodeIfPresent(String.self, forKey: .lastDeviceName)
    }
}
