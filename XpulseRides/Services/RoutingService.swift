import Combine
import CoreLocation
import Foundation
import MapKit

/// A lightweight autocomplete suggestion produced by MapKit as the rider types an address.
struct AddressSuggestion: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
}

/// Provides live, region-biased address and place autocomplete suggestions backed by MKLocalSearchCompleter.
@MainActor
final class AddressAutocompleteService: NSObject, ObservableObject {
    @Published private(set) var suggestions: [AddressSuggestion] = []
    @Published private(set) var isSearching = false

    var region: MKCoordinateRegion? {
        didSet {
            if let region {
                completer.region = region
            }
        }
    }

    private let completer = MKLocalSearchCompleter()
    private var completionsById: [String: MKLocalSearchCompletion] = [:]
    private var debounceTask: Task<Void, Never>?

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func updateQuery(_ rawQuery: String) {
        debounceTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            suggestions = []
            completionsById.removeAll()
            isSearching = false
            completer.cancel()
            return
        }

        isSearching = true
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, let self else { return }
            self.completer.queryFragment = trimmed
        }
    }

    func clear() {
        debounceTask?.cancel()
        completer.cancel()
        suggestions = []
        completionsById.removeAll()
        isSearching = false
    }

    /// Resolves a tapped autocomplete suggestion into a concrete geocoded Waypoint.
    func resolve(_ suggestion: AddressSuggestion) async throws -> Waypoint? {
        guard let completion = completionsById[suggestion.id] else { return nil }
        let request = MKLocalSearch.Request(completion: completion)
        if let region {
            request.region = region
        }
        let response = try await MKLocalSearch(request: request).start()
        guard let item = response.mapItems.first else { return nil }
        let coord = item.placemark.coordinate
        guard CLLocationCoordinate2DIsValid(coord) else { return nil }

        let title = suggestion.title.isEmpty ? (item.name ?? "Ubicación") : suggestion.title
        let subtitle: String
        if !suggestion.subtitle.isEmpty {
            subtitle = suggestion.subtitle
        } else {
            subtitle = [item.placemark.locality, item.placemark.administrativeArea]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        }
        return Waypoint(name: title, subtitle: subtitle, point: GeoPoint(coordinate: coord))
    }
}

extension AddressAutocompleteService: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let rawResults = completer.results
        Task { @MainActor in
            var mapped: [AddressSuggestion] = []
            var lookup: [String: MKLocalSearchCompletion] = [:]
            mapped.reserveCapacity(rawResults.count)

            for item in rawResults {
                let id = "\(item.title)|\(item.subtitle)"
                guard lookup[id] == nil else { continue }
                lookup[id] = item
                mapped.append(AddressSuggestion(id: id, title: item.title, subtitle: item.subtitle))
            }

            self.completionsById = lookup
            self.suggestions = mapped
            self.isSearching = false
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in
            self.isSearching = false
        }
    }
}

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

    /// Resolves a tapped map coordinate into a human-readable Waypoint, falling back to coordinates if offline.
    func reverseGeocode(coordinate: CLLocationCoordinate2D) async -> Waypoint {
        let fallbackCoords = String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
        let fallback = Waypoint(
            name: "Punto en el mapa",
            subtitle: fallbackCoords,
            point: GeoPoint(coordinate: coordinate)
        )
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else {
            return fallback
        }

        let street: String?
        if let thoroughfare = placemark.thoroughfare, !thoroughfare.isEmpty {
            if let number = placemark.subThoroughfare, !number.isEmpty {
                street = "\(thoroughfare) \(number)"
            } else {
                street = thoroughfare
            }
        } else {
            street = placemark.name
        }

        let areaParts = [placemark.subLocality, placemark.locality, placemark.administrativeArea]
            .compactMap { $0 }
            .filter { !$0.isEmpty && $0 != street }

        let resolvedName = (street?.isEmpty == false ? street! : "Punto en el mapa")
        let resolvedSubtitle = areaParts.isEmpty ? fallbackCoords : areaParts.joined(separator: ", ")
        return Waypoint(
            name: resolvedName,
            subtitle: resolvedSubtitle,
            point: GeoPoint(coordinate: coordinate)
        )
    }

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

            var previousStepTail: GeoPoint?
            for step in leg.steps {
                let text = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                let stepCoords = step.polyline.coordinates.map { GeoPoint(coordinate: $0) }
                let anchor = stepCoords.first ?? source.point

                if !text.isEmpty {
                    let turnAngle: Double?
                    if let prevPoint = previousStepTail,
                       let nextPoint = stepCoords.first(where: { $0.distance(to: anchor) >= 6 }) ?? stepCoords.last,
                       prevPoint.distance(to: anchor) >= 6,
                       anchor.distance(to: nextPoint) >= 6 {
                        turnAngle = GeoPoint.signedTurnAngle(from: prevPoint, through: anchor, to: nextPoint)
                    } else {
                        turnAngle = nil
                    }

                    let maneuver = ManeuverType.infer(from: text, turnAngleDegrees: turnAngle)
                    combinedInstructions.append(
                        TurnInstruction(
                            instruction: text,
                            distanceMeters: step.distance,
                            maneuver: maneuver,
                            anchorPoint: anchor
                        )
                    )
                }

                if let endPoint = stepCoords.last {
                    if let beforeEnd = stepCoords.reversed().first(where: { $0.distance(to: endPoint) >= 6 }) {
                        previousStepTail = beforeEnd
                    } else if stepCoords.count >= 2 {
                        previousStepTail = stepCoords[stepCoords.count - 2]
                    }
                }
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
