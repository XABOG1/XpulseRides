import CoreLocation
import Foundation

/// Serializable geographic coordinate with optional telemetry sample fields.
struct GeoPoint: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var altitudeMeters: Double?
    var speedKmh: Double?
    var headingDegrees: Double?
    var horizontalAccuracyMeters: Double?
    var timestamp: Date?

    init(
        latitude: Double,
        longitude: Double,
        altitudeMeters: Double? = nil,
        speedKmh: Double? = nil,
        headingDegrees: Double? = nil,
        horizontalAccuracyMeters: Double? = nil,
        timestamp: Date? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeMeters = altitudeMeters
        self.speedKmh = speedKmh
        self.headingDegrees = headingDegrees
        self.horizontalAccuracyMeters = horizontalAccuracyMeters
        self.timestamp = timestamp
    }

    init(coordinate: CLLocationCoordinate2D, timestamp: Date? = nil) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.timestamp = timestamp
    }

    init(location: CLLocation) {
        self.latitude = location.coordinate.latitude
        self.longitude = location.coordinate.longitude
        self.altitudeMeters = location.verticalAccuracy >= 0 ? location.altitude : nil
        self.speedKmh = location.speed >= 0 ? location.speed * 3.6 : nil
        self.headingDegrees = location.course >= 0 ? location.course : nil
        self.horizontalAccuracyMeters = location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil
        self.timestamp = location.timestamp
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Great-circle distance in meters using the Haversine formula.
    func distance(to other: GeoPoint) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = latitude * .pi / 180.0
        let lat2 = other.latitude * .pi / 180.0
        let dLat = (other.latitude - latitude) * .pi / 180.0
        let dLon = (other.longitude - longitude) * .pi / 180.0

        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return earthRadius * c
    }

    /// Shortest distance in meters from this point to the line segment [start, end],
    /// computed via local equirectangular projection (accurate to sub-centimeter at road scales).
    func distance(toSegmentStart start: GeoPoint, end: GeoPoint) -> Double {
        let refLatRad = latitude * .pi / 180.0
        let metersPerDegLat = 111_132.92
        let metersPerDegLon = 111_412.84 * cos(refLatRad)

        let ax = (start.longitude - longitude) * metersPerDegLon
        let ay = (start.latitude - latitude) * metersPerDegLat
        let bx = (end.longitude - longitude) * metersPerDegLon
        let by = (end.latitude - latitude) * metersPerDegLat

        let abx = bx - ax
        let aby = by - ay
        let abLenSq = abx * abx + aby * aby
        guard abLenSq > 0.0001 else {
            return hypot(ax, ay)
        }

        // Project origin (this point) onto segment AB, clamped to [0, 1].
        let t = min(1.0, max(0.0, -(ax * abx + ay * aby) / abLenSq))
        let closestX = ax + t * abx
        let closestY = ay + t * aby
        return hypot(closestX, closestY)
    }

    /// Shortest distance in meters from `point` to any segment of `polyline`.
    /// Returns `.infinity` when the polyline is empty.
    static func minimumDistance(from point: GeoPoint, toPolyline polyline: [GeoPoint]) -> Double {
        guard !polyline.isEmpty else { return .infinity }
        if polyline.count == 1 {
            return point.distance(to: polyline[0])
        }
        var best = Double.infinity
        for index in 1..<polyline.count {
            let d = point.distance(toSegmentStart: polyline[index - 1], end: polyline[index])
            if d < best {
                best = d
            }
        }
        return best
    }

    /// Computes cumulative path distance in meters across an ordered list of points.
    static func totalDistance(of points: [GeoPoint]) -> Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += points[index - 1].distance(to: points[index])
        }
        return total
    }

    /// Initial forward azimuth (bearing) in degrees [0, 360) from this point to another.
    func bearing(to other: GeoPoint) -> Double {
        let lat1 = latitude * .pi / 180.0
        let lat2 = other.latitude * .pi / 180.0
        let dLon = (other.longitude - longitude) * .pi / 180.0
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let radians = atan2(y, x)
        let degrees = radians * 180.0 / .pi
        return (degrees + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    /// Signed turn angle in degrees [-180, 180] at `vertex` moving from `previous` to `next`.
    /// Negative values indicate left turns, positive values indicate right turns, ~0 indicates straight.
    static func signedTurnAngle(from previous: GeoPoint, through vertex: GeoPoint, to next: GeoPoint) -> Double {
        let inbound = previous.bearing(to: vertex)
        let outbound = vertex.bearing(to: next)
        var delta = outbound - inbound
        while delta > 180.0 { delta -= 360.0 }
        while delta < -180.0 { delta += 360.0 }
        return delta
    }
}
