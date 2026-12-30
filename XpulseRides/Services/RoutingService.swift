import CoreLocation
import Foundation
import MapKit

enum RoutingError: LocalizedError {
    case insufficientWaypoints
    case noRouteFound

    var errorDescription: String? {
        switch self {
        case .insufficientWaypoints:
            return "Agrega al menos un origen y un destino para calcular la ruta."
        case .noRouteFound:
            return "No se encontró una ruta disponible entre las paradas seleccionadas."
        }
    }
}

/// Multi-stop routing and POI search backed natively by Apple MapKit.
final class RoutingService {

    /// Searches places matching a free-text query near the optional map region.
    func searchPlaces(query: String, region: MKCoordinateRegion? = nil) async throws -> [Waypoint] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        request.resultTypes = [.address, .pointOfInterest]
        if let region {
            request.region = region
        }

        let response = try await MKLocalSearch(request: request).start()
        return response.mapItems.compactMap { item in
            let coord = item.placemark.coordinate
            guard CLLocationCoordinate2DIsValid(coord) else { return nil }
            let name = item.name ?? item.placemark.locality ?? "Ubicación"
            let subtitleParts = [item.placemark.thoroughfare, item.placemark.locality, item.placemark.administrativeArea]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            return Waypoint(
                name: name,
                subtitle: subtitleParts.joined(separator: ", "),
                point: GeoPoint(coordinate: coord)
            )
        }
    }

    /// Searches nearby roadside points of interest by category.
    func searchPOIs(category: POICategory, around center: CLLocationCoordinate2D, spanMeters: CLLocationDistance = 12_000) async throws -> [POIItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = category.searchQuery
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(
            center: center,
            latitudinalMeters: spanMeters,
            longitudinalMeters: spanMeters
        )

        let response = try await MKLocalSearch(request: request).start()
        return response.mapItems.map { item in
            let address = [item.placemark.thoroughfare, item.placemark.locality]
                .compactMap { $0 }
                .joined(separator: ", ")
            return POIItem(
                name: item.name ?? category.label,
                address: address.isEmpty ? "Cerca de tu ruta" : address,
                category: category,
                point: GeoPoint(coordinate: item.placemark.coordinate)
            )
        }
    }

    /// Chains MapKit MKDirections leg-by-leg across all ordered waypoints.
    func calculateRoute(name: String, waypoints: [Waypoint]) async throws -> PlannedRoute {
        guard waypoints.count >= 2 else {
            throw RoutingError.insufficientWaypoints
        }

        var combinedPolyline: [GeoPoint] = []
        var combinedInstructions: [TurnInstruction] = []
        var totalDistance: Double = 0
        var totalDuration: TimeInterval = 0

        for index in 0..<(waypoints.count - 1) {
            let source = waypoints[index]
            let destination = waypoints[index + 1]

            if source.point.distance(to: destination.point) < 15 {
                continue
            }

            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: source.coordinate))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination.coordinate))
            request.transportType = .automobile
            request.requestsAlternateRoutes = false

            let response = try await MKDirections(request: request).calculate()
            guard let leg = response.routes.first else {
                throw RoutingError.noRouteFound
            }

            totalDistance += leg.distance
            totalDuration += leg.expectedTravelTime

            let legCoords = leg.polyline.coordinates
            for (coordIndex, coord) in legCoords.enumerated() {
                if !combinedPolyline.isEmpty && coordIndex == 0 { continue }
                combinedPolyline.append(GeoPoint(coordinate: coord))
            }

            for step in leg.steps {
                let text = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let anchor = step.polyline.firstCoordinate.map { GeoPoint(coordinate: $0) } ?? source.point
                let maneuver = ManeuverType.infer(from: text)
                combinedInstructions.append(
                    TurnInstruction(
                        instruction: text,
                        distanceMeters: step.distance,
                        maneuver: maneuver,
                        anchorPoint: anchor
                    )
                )
            }

            if index < waypoints.count - 2 {
                combinedInstructions.append(
                    TurnInstruction(
                        instruction: "Parada intermedia: \(destination.name)",
                        distanceMeters: 0,
                        maneuver: .arrive,
                        anchorPoint: destination.point
                    )
                )
            }
        }

        guard !combinedPolyline.isEmpty else {
            throw RoutingError.noRouteFound
        }

        if let lastStop = waypoints.last {
            combinedInstructions.append(
                TurnInstruction(
                    instruction: "Llegaste a \(lastStop.name)",
                    distanceMeters: 0,
                    maneuver: .arrive,
                    anchorPoint: lastStop.point
                )
            )
        }

        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "\(waypoints.first?.name ?? "Origen") → \(waypoints.last?.name ?? "Destino")"
            : name.trimmingCharacters(in: .whitespacesAndNewlines)

        return PlannedRoute(
            name: resolvedName,
            waypoints: waypoints,
            polyline: combinedPolyline,
            instructions: combinedInstructions,
            totalDistanceMeters: totalDistance,
            expectedDurationSeconds: totalDuration
        )
    }
}

private extension MKPolyline {
    var firstCoordinate: CLLocationCoordinate2D? {
        guard pointCount > 0 else { return nil }
        var coord = CLLocationCoordinate2D()
        getCoordinates(&coord, range: NSRange(location: 0, length: 1))
        return coord
    }

    var coordinates: [CLLocationCoordinate2D] {
        guard pointCount > 0 else { return [] }
        var coords = Array(repeating: CLLocationCoordinate2D(), count: pointCount)
        getCoordinates(&coords, range: NSRange(location: 0, length: pointCount))
        return coords
    }
}
