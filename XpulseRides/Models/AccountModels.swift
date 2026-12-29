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
    var fuelEfficiencyKmPerLiter: Double
    var fuelPricePerLiter: Double?
    var currencySymbol: String
    var bleConfig: BLEProtocolConfig

    static let `default` = RiderSettings(
        requireDashboardToStartRoute: true,
        autoRecordFreeRideWhenConnected: true,
        voiceGuidanceEnabled: true,
        fuelEfficiencyKmPerLiter: 35.0,
        fuelPricePerLiter: nil,
        currencySymbol: "$",
        bleConfig: .template
    )
}
