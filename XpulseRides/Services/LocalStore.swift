import Foundation

/// Offline-first atomic JSON storage for routes, trips, settings, and session state.
final class LocalStore {
    private let baseDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let fileManager = FileManager.default

    private var routesURL: URL { baseDirectory.appendingPathComponent("routes.json") }
    private var tripsURL: URL { baseDirectory.appendingPathComponent("trips.json") }
    private var settingsURL: URL { baseDirectory.appendingPathComponent("settings.json") }
    private var sessionURL: URL { baseDirectory.appendingPathComponent("session.json") }

    init(directory: URL? = nil) {
        if let directory {
            self.baseDirectory = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = appSupport.appendingPathComponent("XpulseRides", isDirectory: true)
        }

        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601

        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601

        ensureDirectoryExists()
    }

    private func ensureDirectoryExists() {
        if !fileManager.fileExists(atPath: baseDirectory.path) {
            try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        }
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try decoder.decode(type, from: data)
        } catch {
            print("[LocalStore] Error reading \(url.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    private func save<T: Encodable>(_ value: T, to url: URL) throws {
        ensureDirectoryExists()
        let data = try encoder.encode(value)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func loadRoutes() -> [PlannedRoute] {
        load([PlannedRoute].self, from: routesURL) ?? []
    }

    func saveRoutes(_ routes: [PlannedRoute]) throws {
        try save(routes, to: routesURL)
    }

    func loadTrips() -> [RecordedTrip] {
        load([RecordedTrip].self, from: tripsURL) ?? []
    }

    func saveTrips(_ trips: [RecordedTrip]) throws {
        try save(trips, to: tripsURL)
    }

    func loadSettings() -> RiderSettings {
        load(RiderSettings.self, from: settingsURL) ?? .default
    }

    func saveSettings(_ settings: RiderSettings) throws {
        try save(settings, to: settingsURL)
    }

    func loadSession() -> AuthSession? {
        load(AuthSession.self, from: sessionURL)
    }

    func saveSession(_ session: AuthSession?) throws {
        if let session {
            try save(session, to: sessionURL)
        } else if fileManager.fileExists(atPath: sessionURL.path) {
            try fileManager.removeItem(at: sessionURL)
        }
    }
}
