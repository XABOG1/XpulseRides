import Foundation

/// Central configuration for Xpulse Rides.
/// Set your own Supabase project URL and anon key to enable cloud accounts and sync.
enum AppConfig {
    static let appDisplayName = "Xpulse Rides"
    static let appVersion = "1.0.0"

    /// Leave empty to run purely offline-first on device without requiring a backend.
    static let supabaseURL: String = ""
    static let supabaseAnonKey: String = ""

    /// CoreBluetooth restoration identifier used by iOS State Restoration.
    static let bleRestoreIdentifier = "com.xpulserides.ble.central"

    /// Default map center (Colombia) when no GPS fix is available yet.
    static let defaultLatitude = 4.7110
    static let defaultLongitude = -74.0721

    static var isCloudConfigured: Bool {
        !supabaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
