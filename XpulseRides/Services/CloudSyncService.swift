import Foundation

/// Synchronizes local routes and trips with your own Supabase PostgreSQL backend via PostgREST RPCs.
final class CloudSyncService {
    private let session: URLSession
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(session: URLSession = .shared) {
        self.session = session
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601

        self.decoder = JSONDecoder()
        // Support both fractional-second and standard ISO-8601 timestamps returned by PostgreSQL/Supabase.
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]

        self.decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = fractional.date(from: string) ?? standard.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(string)"
            )
        }
    }

    struct SyncPayload: Codable {
        var routes: [PlannedRoute]
        var trips: [RecordedTrip]
    }

    func syncLibrary(
        authSession: AuthSession,
        localRoutes: [PlannedRoute],
        localTrips: [RecordedTrip]
    ) async throws -> SyncPayload {
        guard AppConfig.isCloudConfigured else {
            return SyncPayload(routes: localRoutes, trips: localTrips)
        }

        let base = AppConfig.supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let upsertURL = URL(string: base + "/rest/v1/rpc/sync_rider_library") else {
            throw AuthError.invalidResponse
        }

        var request = URLRequest(url: upsertURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let payload = SyncPayload(routes: localRoutes, trips: localTrips)
        let payloadJSON = try encoder.encode(payload)
        let payloadObject = try JSONSerialization.jsonObject(with: payloadJSON)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["p_library": payloadObject])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw AuthError.serverError("No se pudo sincronizar con Supabase.")
        }

        guard let decoded = try? decoder.decode(SyncPayload.self, from: data) else {
            return SyncPayload(
                routes: localRoutes.map { var r = $0; r.needsSync = false; return r },
                trips: localTrips.map { var t = $0; t.needsSync = false; return t }
            )
        }
        return decoded
    }
}
