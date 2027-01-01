import Foundation

/// Authenticated rider profile.
struct UserProfile: Codable, Equatable, Sendable {
    var id: String
    var email: String
    var displayName: String
    var provider: AuthProvider
}

enum AuthProvider: String, Codable, Sendable {
    case email
    case apple
    case google

    var label: String {
        switch self {
        case .email: return "Correo electrónico"
        case .apple: return "Apple"
        case .google: return "Google"
        }
    }
}

/// Stored authentication session tokens (in production, migrate refresh tokens to Keychain).
struct AuthSession: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date?
    var user: UserProfile

    var isExpired: Bool {
        guard let expiresAt else { return false }
        return Date() >= expiresAt
    }
}

/// Cloud sync status indicator.
enum SyncStatus: Equatable, Sendable {
    case idle
    case localOnly
    case syncing
    case synced(Date)
    case error(String)

    var description: String {
        switch self {
        case .idle: return "En espera"
        case .localOnly: return "Solo en el teléfono"
        case .syncing: return "Sincronizando..."
        case .synced(let date): return "Sincronizado: \(RideFormatters.dateTime(date))"
        case .error(let msg): return "Error de sincronización: \(msg)"
        }
    }
}

/// Persistent rider preferences and vehicle reference settings.
struct RiderSettings: Codable, Equatable, Sendable {
    var requireDashboardToStartRoute: Bool
    var autoRecordFreeRideWhenConnected: Bool
    var voiceGuidanceEnabled: Bool
    var autoRerouteEnabled: Bool
    var showStraightWhenFar: Bool
    var showLockScreenNavigation: Bool
    var forwardWhatsAppNotifications: Bool
    var forwardWhatsAppBusinessNotifications: Bool
    var fuelEfficiencyKmPerLiter: Double
    var fuelPricePerLiter: Double?
    var currencySymbol: String
    var mapStyle: OSMMapStyle
    var bleConfig: BLEProtocolConfig

    static let `default` = RiderSettings(
        requireDashboardToStartRoute: true,
        autoRecordFreeRideWhenConnected: true,
        voiceGuidanceEnabled: true,
        autoRerouteEnabled: true,
        showStraightWhenFar: true,
        showLockScreenNavigation: true,
        forwardWhatsAppNotifications: true,
        forwardWhatsAppBusinessNotifications: true,
        fuelEfficiencyKmPerLiter: 35.0,
        fuelPricePerLiter: nil,
        currencySymbol: "$",
        mapStyle: .standard,
        bleConfig: .xpulse200Default
    )

    init(
        requireDashboardToStartRoute: Bool,
        autoRecordFreeRideWhenConnected: Bool,
        voiceGuidanceEnabled: Bool,
        autoRerouteEnabled: Bool = true,
        showStraightWhenFar: Bool = true,
        showLockScreenNavigation: Bool = true,
        forwardWhatsAppNotifications: Bool = true,
        forwardWhatsAppBusinessNotifications: Bool = true,
        fuelEfficiencyKmPerLiter: Double,
        fuelPricePerLiter: Double?,
        currencySymbol: String,
        mapStyle: OSMMapStyle = .standard,
        bleConfig: BLEProtocolConfig = .xpulse200Default
    ) {
        self.requireDashboardToStartRoute = requireDashboardToStartRoute
        self.autoRecordFreeRideWhenConnected = autoRecordFreeRideWhenConnected
        self.voiceGuidanceEnabled = voiceGuidanceEnabled
        self.autoRerouteEnabled = autoRerouteEnabled
        self.showStraightWhenFar = showStraightWhenFar
        self.showLockScreenNavigation = showLockScreenNavigation
        self.forwardWhatsAppNotifications = forwardWhatsAppNotifications
        self.forwardWhatsAppBusinessNotifications = forwardWhatsAppBusinessNotifications
        self.fuelEfficiencyKmPerLiter = fuelEfficiencyKmPerLiter
        self.fuelPricePerLiter = fuelPricePerLiter
        self.currencySymbol = currencySymbol
        self.mapStyle = mapStyle
        self.bleConfig = bleConfig
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        requireDashboardToStartRoute = try container.decodeIfPresent(Bool.self, forKey: .requireDashboardToStartRoute) ?? true
        autoRecordFreeRideWhenConnected = try container.decodeIfPresent(Bool.self, forKey: .autoRecordFreeRideWhenConnected) ?? true
        voiceGuidanceEnabled = try container.decodeIfPresent(Bool.self, forKey: .voiceGuidanceEnabled) ?? true
        autoRerouteEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoRerouteEnabled) ?? true
        showStraightWhenFar = try container.decodeIfPresent(Bool.self, forKey: .showStraightWhenFar) ?? true
        showLockScreenNavigation = try container.decodeIfPresent(Bool.self, forKey: .showLockScreenNavigation) ?? true
        forwardWhatsAppNotifications = try container.decodeIfPresent(Bool.self, forKey: .forwardWhatsAppNotifications) ?? true
        forwardWhatsAppBusinessNotifications = try container.decodeIfPresent(Bool.self, forKey: .forwardWhatsAppBusinessNotifications) ?? true
        fuelEfficiencyKmPerLiter = try container.decodeIfPresent(Double.self, forKey: .fuelEfficiencyKmPerLiter) ?? 35.0
        fuelPricePerLiter = try container.decodeIfPresent(Double.self, forKey: .fuelPricePerLiter)
        currencySymbol = try container.decodeIfPresent(String.self, forKey: .currencySymbol) ?? "$"
        mapStyle = try container.decodeIfPresent(OSMMapStyle.self, forKey: .mapStyle) ?? .standard
        bleConfig = try container.decodeIfPresent(BLEProtocolConfig.self, forKey: .bleConfig) ?? .xpulse200Default
    }
}
