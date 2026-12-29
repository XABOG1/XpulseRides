import MapKit
import SwiftUI

/// Read-only MapKit preview rendering a saved route polyline or recorded trip track.
struct RoutePreviewMap: View {
    let coordinates: [GeoPoint]
    var waypoints: [Waypoint] = []
    var strokeColor: Color = AppTheme.accent
    var height: CGFloat = 150

    private var initialPosition: MapCameraPosition {
        guard let region = Self.boundingRegion(for: coordinates) else {
            return .region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: AppConfig.defaultLatitude, longitude: AppConfig.defaultLongitude),
                    span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
                )
            )
        }
        return .region(region)
    }

    var body: some View {
        Map(initialPosition: initialPosition, interactionModes: []) {
            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates.map(\.coordinate))
                    .stroke(strokeColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }

            if !waypoints.isEmpty {
                ForEach(Array(waypoints.enumerated()), id: \.element.id) { index, stop in
                    Annotation(stop.name, coordinate: stop.coordinate) {
                        ZStack {
                            Circle()
                                .fill(index == 0 ? AppTheme.success : (index == waypoints.count - 1 ? AppTheme.accent : AppTheme.info))
                                .frame(width: 14, height: 14)
                            Circle()
                                .stroke(Color.white, lineWidth: 2)
                                .frame(width: 14, height: 14)
                        }
                    }
                }
            } else if let start = coordinates.first, let end = coordinates.last, coordinates.count > 1 {
                Marker("Inicio", coordinate: start.coordinate).tint(AppTheme.success)
                Marker("Fin", coordinate: end.coordinate).tint(AppTheme.accent)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }

    static func boundingRegion(for points: [GeoPoint]) -> MKCoordinateRegion? {
        guard !points.isEmpty else { return nil }
        var minLat = points[0].latitude
        var maxLat = points[0].latitude
        var minLon = points[0].longitude
        var maxLon = points[0].longitude

        for p in points {
            minLat = min(minLat, p.latitude)
            maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude)
            maxLon = max(maxLon, p.longitude)
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let latDelta = max((maxLat - minLat) * 1.35, 0.015)
        let lonDelta = max((maxLon - minLon) * 1.35, 0.015)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}
