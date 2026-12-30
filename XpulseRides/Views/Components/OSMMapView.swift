import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Explicit one-shot camera command so programmatic moves never fight user panning/zooming.
struct OSMCameraRequest: Equatable {
    let id: String
    let region: MKCoordinateRegion
    let animated: Bool

    init(id: String = UUID().uuidString, region: MKCoordinateRegion, animated: Bool = true) {
        self.id = id
        self.region = region
        self.animated = animated
    }

    static func == (lhs: OSMCameraRequest, rhs: OSMCameraRequest) -> Bool {
        lhs.id == rhs.id
    }
}

/// Interactive or preview OpenStreetMap map rendered via MKMapView + OSMTileOverlay.
/// Completely replaces Apple base map tiles while preserving native gestures,
/// user location blue dot, compass, scale bar, polylines, and custom markers.
struct OSMMapView: UIViewRepresentable {
    var style: OSMMapStyle = .standard
    var isInteractive: Bool = true
    var showsUserLocation: Bool = true
    var showsControls: Bool = true
    var cameraRequest: OSMCameraRequest? = nil
    var routePolyline: [GeoPoint] = []
    var routeColor: UIColor = UIColor(AppTheme.accent)
    var routeLineWidth: CGFloat = 5
    var trackPolyline: [GeoPoint] = []
    var trackColor: UIColor = UIColor(AppTheme.info)
    var waypoints: [Waypoint] = []
    var showStartEndFallbackMarkers: Bool = false
    var pois: [POIItem] = []
    var onRegionChange: ((MKCoordinateRegion) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onRegionChange: onRegionChange)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.isScrollEnabled = isInteractive
        mapView.isZoomEnabled = isInteractive
        mapView.isRotateEnabled = isInteractive
        mapView.isPitchEnabled = false
        mapView.showsUserLocation = showsUserLocation
        mapView.showsCompass = showsControls
        mapView.showsScale = showsControls
        mapView.showsBuildings = false
        mapView.showsTraffic = false
        mapView.pointOfInterestFilter = .excludingAll

        // Hide Apple base map content under our OSM tile overlay
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        config.showsTraffic = false
        mapView.preferredConfiguration = config

        let overlay = OSMTileOverlay(style: style)
        context.coordinator.tileOverlay = overlay
        context.coordinator.currentStyle = style
        mapView.addOverlay(overlay, level: .aboveLabels)

        if let initialRegion = cameraRequest?.region {
            mapView.setRegion(initialRegion, animated: false)
            context.coordinator.lastCameraRequestId = cameraRequest?.id
        } else {
            let defaultRegion = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: AppConfig.defaultLatitude, longitude: AppConfig.defaultLongitude),
                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            )
            mapView.setRegion(defaultRegion, animated: false)
        }

        updateOverlaysAndAnnotations(mapView: mapView, coordinator: context.coordinator)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.onRegionChange = onRegionChange
        mapView.showsUserLocation = showsUserLocation
        mapView.isScrollEnabled = isInteractive
        mapView.isZoomEnabled = isInteractive
        mapView.isRotateEnabled = isInteractive
        mapView.showsCompass = showsControls
        mapView.showsScale = showsControls

        if context.coordinator.currentStyle != style {
            if let oldOverlay = context.coordinator.tileOverlay {
                mapView.removeOverlay(oldOverlay)
            }
            let newOverlay = OSMTileOverlay(style: style)
            context.coordinator.tileOverlay = newOverlay
            context.coordinator.currentStyle = style
            mapView.insertOverlay(newOverlay, at: 0, level: .aboveLabels)
        }

        if let request = cameraRequest, request.id != context.coordinator.lastCameraRequestId {
            context.coordinator.lastCameraRequestId = request.id
            mapView.setRegion(request.region, animated: request.animated)
        }

        updateOverlaysAndAnnotations(mapView: mapView, coordinator: context.coordinator)
    }

    private func updateOverlaysAndAnnotations(mapView: MKMapView, coordinator: Coordinator) {
        // Update route polyline only when coordinates or style actually change
        let routeKey = Self.polylineSignature(routePolyline) + "|\(routeLineWidth)|\(routeColor.description)"
        if coordinator.lastRouteKey != routeKey {
            coordinator.lastRouteKey = routeKey
            if let old = coordinator.routeOverlay {
                mapView.removeOverlay(old)
                coordinator.routeOverlay = nil
            }
            if routePolyline.count > 1 {
                let coords = routePolyline.map(\.coordinate)
                let poly = TaggedPolyline(coordinates: coords, count: coords.count)
                poly.kind = .route
                poly.strokeColor = routeColor
                poly.lineWidth = routeLineWidth
                coordinator.routeOverlay = poly
                if let tiles = coordinator.tileOverlay {
                    mapView.insertOverlay(poly, above: tiles)
                } else {
                    mapView.addOverlay(poly, level: .aboveLabels)
                }
            }
        }

        // Update live breadcrumb track polyline only when changed
        let trackKey = Self.polylineSignature(trackPolyline)
        if coordinator.lastTrackKey != trackKey {
            coordinator.lastTrackKey = trackKey
            if let old = coordinator.trackOverlay {
                mapView.removeOverlay(old)
                coordinator.trackOverlay = nil
            }
            if trackPolyline.count > 1 {
                let coords = trackPolyline.map(\.coordinate)
                let poly = TaggedPolyline(coordinates: coords, count: coords.count)
                poly.kind = .track
                poly.strokeColor = trackColor
                poly.lineWidth = 4
                coordinator.trackOverlay = poly
                if let tiles = coordinator.tileOverlay {
                    mapView.insertOverlay(poly, above: tiles)
                } else {
                    mapView.addOverlay(poly, level: .aboveLabels)
                }
            }
        }

        // Update waypoint and POI annotations only when changed
        let waypointKey = waypoints.map { "\($0.id.uuidString)" }.joined(separator: ",")
            + "|fb:\(showStartEndFallbackMarkers ? Self.polylineSignature(routePolyline) : "")"
        if coordinator.lastWaypointKey != waypointKey {
            coordinator.lastWaypointKey = waypointKey
            mapView.removeAnnotations(coordinator.waypointAnnotations)
            coordinator.waypointAnnotations.removeAll()

            if !waypoints.isEmpty {
                for (index, stop) in waypoints.enumerated() {
                    let ann = OSMMarkerAnnotation(
                        coordinate: stop.coordinate,
                        title: stop.name,
                        subtitle: stop.subtitle.isEmpty ? nil : stop.subtitle,
                        systemImage: index == 0 ? "circle.fill" : (index == waypoints.count - 1 ? "flag.checkered" : "mappin"),
                        tintColor: index == 0
                            ? UIColor(AppTheme.success)
                            : (index == waypoints.count - 1 ? UIColor(AppTheme.accent) : UIColor(AppTheme.info)),
                        displayPriority: .required
                    )
                    coordinator.waypointAnnotations.append(ann)
                }
            } else if showStartEndFallbackMarkers, let start = routePolyline.first, let end = routePolyline.last, routePolyline.count > 1 {
                coordinator.waypointAnnotations.append(
                    OSMMarkerAnnotation(
                        coordinate: start.coordinate,
                        title: "Inicio",
                        systemImage: "play.fill",
                        tintColor: UIColor(AppTheme.success),
                        displayPriority: .required
                    )
                )
                coordinator.waypointAnnotations.append(
                    OSMMarkerAnnotation(
                        coordinate: end.coordinate,
                        title: "Fin",
                        systemImage: "flag.checkered",
                        tintColor: UIColor(AppTheme.accent),
                        displayPriority: .required
                    )
                )
            }
            mapView.addAnnotations(coordinator.waypointAnnotations)
        }

        let poiKey = pois.map { $0.id.uuidString }.joined(separator: ",")
        if coordinator.lastPOIKey != poiKey {
            coordinator.lastPOIKey = poiKey
            mapView.removeAnnotations(coordinator.poiAnnotations)
            coordinator.poiAnnotations.removeAll()

            for item in pois {
                let tint: UIColor
                switch item.category {
                case .fuel: tint = UIColor(AppTheme.accent)
                case .food: tint = UIColor(AppTheme.warning)
                case .atm: tint = UIColor(AppTheme.success)
                case .pharmacy: tint = UIColor(AppTheme.info)
                }
                let ann = OSMMarkerAnnotation(
                    coordinate: item.point.coordinate,
                    title: item.name,
                    subtitle: item.address,
                    systemImage: item.category.systemImage,
                    tintColor: tint,
                    displayPriority: .defaultHigh
                )
                coordinator.poiAnnotations.append(ann)
            }
            mapView.addAnnotations(coordinator.poiAnnotations)
        }
    }

    private static func polylineSignature(_ points: [GeoPoint]) -> String {
        guard let first = points.first, let last = points.last else { return "0" }
        return "\(points.count):\(first.latitude),\(first.longitude):\(last.latitude),\(last.longitude)"
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onRegionChange: ((MKCoordinateRegion) -> Void)?
        var tileOverlay: OSMTileOverlay?
        var currentStyle: OSMMapStyle = .standard
        var routeOverlay: TaggedPolyline?
        var trackOverlay: TaggedPolyline?
        var waypointAnnotations: [MKAnnotation] = []
        var poiAnnotations: [MKAnnotation] = []

        var lastCameraRequestId: String?
        var lastRouteKey: String = ""
        var lastTrackKey: String = ""
        var lastWaypointKey: String = ""
        var lastPOIKey: String = ""

        init(onRegionChange: ((MKCoordinateRegion) -> Void)?) {
            self.onRegionChange = onRegionChange
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tileOverlay = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tileOverlay)
            }
            if let polyline = overlay as? TaggedPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = polyline.strokeColor
                renderer.lineWidth = polyline.lineWidth
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation {
                return nil
            }
            guard let marker = annotation as? OSMMarkerAnnotation else {
                return nil
            }
            let reuseId = "OSMMarkerView"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: reuseId) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: marker, reuseIdentifier: reuseId)
            view.annotation = marker
            view.markerTintColor = marker.tintColor
            view.glyphImage = UIImage(systemName: marker.systemImage)
            view.canShowCallout = true
            view.displayPriority = marker.displayPriority
            return view
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            guard mapView.isScrollEnabled || mapView.isZoomEnabled else { return }
            let region = mapView.region
            DispatchQueue.main.async { [weak self] in
                self?.onRegionChange?(region)
            }
        }
    }
}

final class TaggedPolyline: MKPolyline {
    enum Kind {
        case route
        case track
    }
    var kind: Kind = .route
    var strokeColor: UIColor = UIColor(AppTheme.accent)
    var lineWidth: CGFloat = 5
}

final class OSMMarkerAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let subtitle: String?
    let systemImage: String
    let tintColor: UIColor
    let displayPriority: MKFeatureDisplayPriority

    init(
        coordinate: CLLocationCoordinate2D,
        title: String?,
        subtitle: String? = nil,
        systemImage: String,
        tintColor: UIColor,
        displayPriority: MKFeatureDisplayPriority
    ) {
        self.coordinate = coordinate
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.tintColor = tintColor
        self.displayPriority = displayPriority
    }
}

/// Compact required OpenStreetMap copyright attribution link.
struct OSMAttributionBadge: View {
    let style: OSMMapStyle

    var body: some View {
        Link(destination: style.attributionURL) {
            Text(style.attributionText)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.55))
                )
        }
    }
}
