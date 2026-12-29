import Foundation

/// Indicates whether a trip followed a planned route or was recorded automatically in free-ride mode.
enum TripMode: String, Codable, Sendable {
    case guided
    case freeRide

    var displayName: String {
        switch self {
        case .guided: return "Ruta guiada"
        case .freeRide: return "Trayecto libre"
        }
    }
}

/// Reference fuel consumption estimate calculated from distance and rider efficiency setting.
struct FuelEstimate: Codable, Hashable, Sendable {
    var liters: Double
    var kmPerLiterUsed: Double
    var estimatedCost: Double?

    static func compute(distanceMeters: Double, kmPerLiter: Double, pricePerLiter: Double?) -> FuelEstimate {
        let safeEfficiency = max(1.0, kmPerLiter)
        let km = max(0, distanceMeters) / 1000.0
        let liters = km / safeEfficiency
        let cost = pricePerLiter.flatMap { $0 > 0 ? liters * $0 : nil }
        return FuelEstimate(liters: liters, kmPerLiterUsed: safeEfficiency, estimatedCost: cost)
    }
}

/// Summary telemetry metrics for a trip.
struct TripStats: Codable, Hashable, Sendable {
    var distanceMeters: Double
    var durationSeconds: TimeInterval
    var averageSpeedKmh: Double
    var maxSpeedKmh: Double
    var elevationGainMeters: Double

    static let empty = TripStats(
        distanceMeters: 0,
        durationSeconds: 0,
        averageSpeedKmh: 0,
        maxSpeedKmh: 0,
        elevationGainMeters: 0
    )

    static func compute(from samples: [GeoPoint], startedAt: Date, endedAt: Date) -> TripStats {
        let distance = GeoPoint.totalDistance(of: samples)
        let duration = max(0, endedAt.timeIntervalSince(startedAt))
        let avgSpeed = duration > 0 ? (distance / 1000.0) / (duration / 3600.0) : 0
        let maxSpeed = samples.compactMap(\.speedKmh).filter { $0.isFinite && $0 >= 0 && $0 < 250 }.max() ?? 0

        var elevationGain = 0.0
        var lastAltitude: Double?
        for sample in samples {
            guard let alt = sample.altitudeMeters else { continue }
            if let prev = lastAltitude {
                let delta = alt - prev
                if delta > 1.5 { // filter small GPS vertical jitter
                    elevationGain += delta
                }
            }
            lastAltitude = alt
        }

        return TripStats(
            distanceMeters: distance,
            durationSeconds: duration,
            averageSpeedKmh: avgSpeed,
            maxSpeedKmh: maxSpeed,
            elevationGainMeters: elevationGain
        )
    }
}

/// A recorded motorcycle journey (guided or auto-recorded free ride).
struct RecordedTrip: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var mode: TripMode
    var routeId: UUID?
    var startedAt: Date
    var endedAt: Date
    var samples: [GeoPoint]
    var stats: TripStats
    var fuelEstimate: FuelEstimate
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        title: String,
        mode: TripMode,
        routeId: UUID? = nil,
        startedAt: Date,
        endedAt: Date,
        samples: [GeoPoint],
        stats: TripStats,
        fuelEstimate: FuelEstimate,
        needsSync: Bool = true
    ) {
        self.id = id
        self.title = title
        self.mode = mode
        self.routeId = routeId
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.samples = samples
        self.stats = stats
        self.fuelEstimate = fuelEstimate
        self.needsSync = needsSync
    }

    /// Exports the recorded track as standard GPX 1.1 XML.
    func toGPX() -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Xpulse Rides for iOS" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>\(title.xmlEscaped)</name>
            <time>\(iso.string(from: startedAt))</time>
          </metadata>
          <trk>
            <name>\(title.xmlEscaped)</name>
            <type>\(mode.rawValue)</type>
            <trkseg>
        """
        for point in samples {
            xml += "\n      <trkpt lat=\"\(point.latitude)\" lon=\"\(point.longitude)\">"
            if let alt = point.altitudeMeters {
                xml += "<ele>\(String(format: "%.1f", alt))</ele>"
            }
            if let ts = point.timestamp {
                xml += "<time>\(iso.string(from: ts))</time>"
            }
            xml += "</trkpt>"
        }
        xml += """

            </trkseg>
          </trk>
        </gpx>
        """
        return xml
    }
}

private extension String {
    var xmlEscaped: String {
        self
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
