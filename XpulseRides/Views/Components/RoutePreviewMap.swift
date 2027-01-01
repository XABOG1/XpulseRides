import MapKit
import SwiftUI
import UIKit

/// Read-only OpenStreetMap preview rendering a saved route polyline or recorded trip track.
struct RoutePreviewMap: View {
    let coordinates: [GeoPoint]
    var waypoints: [Waypoint] = []
    var strokeColor: Color = AppTheme.routeStroke
    var mapStyle: OSMMapStyle = .standard
    var height: CGFloat = 150

    private var cameraRequest: OSMCameraRequest {
        let region = Self.boundingRegion(for: coordinates) ?? MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: AppConfig.defaultLatitude, longitude: AppConfig.defaultLongitude),
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
        )
        let key = String(format: "%.5f,%.5f:%.5f,%.5f", region.center.latitude, region.center.longitude, region.span.latitudeDelta, region.span.longitudeDelta)
        return OSMCameraRequest(id: key, region: region, animated: false)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            OSMMapView(
                style: mapStyle,
                isInteractive: false,
                showsUserLocation: false,
                showsControls: false,
                cameraRequest: cameraRequest,
                routePolyline: coordinates,
                routeColor: UIColor(strokeColor),
                routeLineWidth: 4,
                waypoints: waypoints,
                showStartEndFallbackMarkers: waypoints.isEmpty
            )
            OSMAttributionBadge(style: mapStyle)
                .padding(6)
        }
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
