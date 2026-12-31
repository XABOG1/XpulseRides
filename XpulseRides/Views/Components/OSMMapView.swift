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
    var routeColor: UIColor = UIColor(AppTheme.routeStroke)
    var routeLineWidth: CGFloat = 5
    var trackPolyline: [GeoPoint] = []
    var trackColor: UIColor = UIColor(AppTheme.info)
    var waypoints: [Waypoint] = []
    var destinationPin: Waypoint? = nil
    var showStartEndFallbackMarkers: Bool = false
    var pois: [POIItem] = []
    var onRegionChange: ((MKCoordinateRegion) -> Void)? = nil
    var onMapTap: ((CLLocationCoordinate2D) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onRegionChange: onRegionChange, onMapTap: onMapTap)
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

        let tapGesture = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        tapGesture.numberOfTapsRequired = 1
        tapGesture.cancelsTouchesInView = false
        tapGesture.delegate = context.coordinator
        mapView.addGestureRecognizer(tapGesture)
        context.coordinator.tapGesture = tapGesture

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
        context.coordinator.onMapTap = onMapTap
        context.coordinator.tapGesture?.isEnabled = isInteractive && (onMapTap != nil)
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
        // Update route polyline (with a dark obsidian casing underneath for crisp contrast over light OSM tiles)
        let routeKey = Self.polylineSignature(routePolyline) + "|\(routeLineWidth)|\(routeColor.description)"
        if coordinator.lastRouteKey != routeKey {
            coordinator.lastRouteKey = routeKey
            if let oldCasing = coordinator.routeCasingOverlay {
                mapView.removeOverlay(oldCasing)
                coordinator.routeCasingOverlay = nil
            }
            if let old = coordinator.routeOverlay {
                mapView.removeOverlay(old)
                coordinator.routeOverlay = nil
            }
            if routePolyline.count > 1 {
                let coords = routePolyline.map(\.coordinate)
                let casing = TaggedPolyline(coordinates: coords, count: coords.count)
                casing.kind = .route
                casing.strokeColor = UIColor(AppTheme.background).withAlphaComponent(0.92)
                casing.lineWidth = routeLineWidth + 3.5

                let poly = TaggedPolyline(coordinates: coords, count: coords.count)
                poly.kind = .route
                poly.strokeColor = routeColor
                poly.lineWidth = routeLineWidth

                coordinator.routeCasingOverlay = casing
                coordinator.routeOverlay = poly
                if let tiles = coordinator.tileOverlay {
                    mapView.insertOverlay(casing, above: tiles)
                    mapView.insertOverlay(poly, above: casing)
                } else {
                    mapView.addOverlay(casing, level: .aboveLabels)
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

        // Update temporary tapped destination pin independently
        let destKey = destinationPin.map { "\($0.id.uuidString)|\($0.name)|\($0.point.latitude),\($0.point.longitude)" } ?? ""
        if coordinator.lastDestinationPinKey != destKey {
            coordinator.lastDestinationPinKey = destKey
            if let oldPin = coordinator.destinationAnnotation {
                mapView.removeAnnotation(oldPin)
                coordinator.destinationAnnotation = nil
            }
            if let destinationPin {
                let ann = OSMMarkerAnnotation(
                    coordinate: destinationPin.coordinate,
                    title: destinationPin.name,
                    subtitle: destinationPin.subtitle.isEmpty ? nil : destinationPin.subtitle,
                    systemImage: "flag.checkered",
                    tintColor: UIColor(AppTheme.accent),
                    displayPriority: .required
                )
                coordinator.destinationAnnotation = ann
                mapView.addAnnotation(ann)
            }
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

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var onRegionChange: ((MKCoordinateRegion) -> Void)?
        var onMapTap: ((CLLocationCoordinate2D) -> Void)?
        var tapGesture: UITapGestureRecognizer?
        var tileOverlay: OSMTileOverlay?
        var currentStyle: OSMMapStyle = .standard
        var routeCasingOverlay: TaggedPolyline?
        var routeOverlay: TaggedPolyline?
        var trackOverlay: TaggedPolyline?
        var waypointAnnotations: [MKAnnotation] = []
        var destinationAnnotation: MKAnnotation?
        var poiAnnotations: [MKAnnotation] = []

        var lastCameraRequestId: String?
        var lastRouteKey: String = ""
        var lastTrackKey: String = ""
        var lastWaypointKey: String = ""
        var lastDestinationPinKey: String = ""
        var lastPOIKey: String = ""

        init(
            onRegionChange: ((MKCoordinateRegion) -> Void)?,
            onMapTap: ((CLLocationCoordinate2D) -> Void)?
        ) {
            self.onRegionChange = onRegionChange
            self.onMapTap = onMapTap
        }

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended,
                  let mapView = gesture.view as? MKMapView,
                  let onMapTap else { return }
            let point = gesture.location(in: mapView)
            let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
            guard CLLocationCoordinate2DIsValid(coordinate) else { return }
            onMapTap(coordinate)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var current: UIView? = touch.view
            while let view = current {
                if view is MKAnnotationView || view is UIControl {
                    return false
                }
                current = view.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if let tap = otherGestureRecognizer as? UITapGestureRecognizer, tap.numberOfTapsRequired == 2 {
                return true
            }
            return false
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
    var strokeColor: UIColor = UIColor(AppTheme.routeStroke)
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
