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

    /// Result of projecting a geographic coordinate onto a route polyline.
    struct PolylineProjection: Equatable, Sendable {
        let segmentIndex: Int
        let segmentFraction: Double
        let closestPoint: GeoPoint
        let distanceFromPolylineMeters: Double
        let distanceAlongRouteMeters: Double
    }

    /// Projects this point onto the segment [start, end] using local equirectangular coordinates.
    private func projectOntoSegment(start: GeoPoint, end: GeoPoint) -> (t: Double, closest: GeoPoint, distance: Double) {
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
            return (0.0, start, hypot(ax, ay))
        }

        // Project origin (this point) onto segment AB, clamped to [0, 1].
        let t = min(1.0, max(0.0, -(ax * abx + ay * aby) / abLenSq))
        let closestX = ax + t * abx
        let closestY = ay + t * aby
        let closest = GeoPoint(
            latitude: start.latitude + (end.latitude - start.latitude) * t,
            longitude: start.longitude + (end.longitude - start.longitude) * t
        )
        return (t, closest, hypot(closestX, closestY))
    }

    /// Shortest distance in meters from this point to the line segment [start, end],
    /// computed via local equirectangular projection (accurate to sub-centimeter at road scales).
    func distance(toSegmentStart start: GeoPoint, end: GeoPoint) -> Double {
        projectOntoSegment(start: start, end: end).distance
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

    /// Cumulative distances in meters at each vertex of `polyline`.
    static func cumulativeDistances(of polyline: [GeoPoint]) -> [Double] {
        guard !polyline.isEmpty else { return [] }
        var result = Array(repeating: 0.0, count: polyline.count)
        for index in 1..<polyline.count {
            result[index] = result[index - 1] + polyline[index - 1].distance(to: polyline[index])
        }
        return result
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

    /// Projects `point` onto `polyline`, optionally restricting search to a local window starting at
    /// `startSegmentIndex` so self-overlapping routes progress monotonically without jumping ahead.
    static func project(
        point: GeoPoint,
        ontoPolyline polyline: [GeoPoint],
        cumulativeDistances cachedCumulative: [Double]? = nil,
        startSegmentIndex: Int = 0,
        endSegmentIndex: Int? = nil
    ) -> PolylineProjection? {
        guard !polyline.isEmpty else { return nil }
        if polyline.count == 1 {
            return PolylineProjection(
                segmentIndex: 0,
                segmentFraction: 0,
                closestPoint: polyline[0],
                distanceFromPolylineMeters: point.distance(to: polyline[0]),
                distanceAlongRouteMeters: 0
            )
        }

        let cumulative = cachedCumulative ?? cumulativeDistances(of: polyline)
        let maxSeg = polyline.count - 2
        let lower = min(max(0, startSegmentIndex), maxSeg)
        let upper = min(max(lower, endSegmentIndex ?? maxSeg), maxSeg)

        var bestSeg = lower
        var bestT = 0.0
        var bestClosest = polyline[lower]
        var bestDist = Double.infinity

        for segIndex in lower...upper {
            let start = polyline[segIndex]
            let end = polyline[segIndex + 1]
            let proj = point.projectOntoSegment(start: start, end: end)
            if proj.distance < bestDist {
                bestDist = proj.distance
                bestSeg = segIndex
                bestT = proj.t
                bestClosest = proj.closest
            }
        }

        let segLength = cumulative[bestSeg + 1] - cumulative[bestSeg]
        let along = cumulative[bestSeg] + segLength * bestT
        return PolylineProjection(
            segmentIndex: bestSeg,
            segmentFraction: bestT,
            closestPoint: bestClosest,
            distanceFromPolylineMeters: bestDist,
            distanceAlongRouteMeters: along
        )
    }

    /// Interpolates the coordinate along `polyline` located at `targetDistance` meters from the start.
    static func point(alongPolyline polyline: [GeoPoint], atDistance targetDistance: Double) -> GeoPoint? {
        guard let first = polyline.first else { return nil }
        guard polyline.count > 1, targetDistance > 0 else { return first }

        var walked = 0.0
        for index in 1..<polyline.count {
            let start = polyline[index - 1]
            let end = polyline[index]
            let segLen = start.distance(to: end)
            if walked + segLen >= targetDistance {
                guard segLen > 0.0001 else { return end }
                let t = min(1.0, max(0.0, (targetDistance - walked) / segLen))
                return GeoPoint(
                    latitude: start.latitude + (end.latitude - start.latitude) * t,
                    longitude: start.longitude + (end.longitude - start.longitude) * t
                )
            }
            walked += segLen
        }
        return polyline.last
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
