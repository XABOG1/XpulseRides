import CoreLocation
import Foundation

/// A named point along a planned route (origin, intermediate stop, or destination).
struct Waypoint: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var subtitle: String
    var point: GeoPoint

    init(id: UUID = UUID(), name: String, subtitle: String = "", point: GeoPoint) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.point = point
    }

    var coordinate: CLLocationCoordinate2D {
        point.coordinate
    }
}

/// Normalized turn maneuver types used both in-app and by the BLE dashboard encoder.
enum ManeuverType: String, Codable, CaseIterable, Sendable {
    case depart
    case straight
    case slightLeft
    case left
    case sharpLeft
    case slightRight
    case right
    case sharpRight
    case uTurn
    case roundabout
    case arrive

    var systemImage: String {
        switch self {
        case .depart: return "location.north.circle.fill"
        case .straight: return "arrow.up"
        case .slightLeft: return "arrow.up.left"
        case .left: return "arrow.turn.up.left"
        case .sharpLeft: return "arrow.uturn.left"
        case .slightRight: return "arrow.up.right"
        case .right: return "arrow.turn.up.right"
        case .sharpRight: return "arrow.uturn.right"
        case .uTurn: return "arrow.uturn.down"
        case .roundabout: return "arrow.triangle.2.circlepath"
        case .arrive: return "flag.checkered"
        }
    }

    /// Infers a maneuver icon from a localized turn instruction string returned by MapKit.
    static func infer(from instruction: String) -> ManeuverType {
        let lower = instruction.lowercased()
        if lower.contains("destino") || lower.contains("lleg") || lower.contains("arrive") {
            return .arrive
        }
        if lower.contains("glorieta") || lower.contains("rotonda") || lower.contains("roundabout") {
            return .roundabout
        }
        if lower.contains("vuelta en u") || lower.contains("retorno") || lower.contains("u-turn") {
            return .uTurn
        }
        if lower.contains("izquierda cerrada") || lower.contains("fuerte a la izquierda") {
            return .sharpLeft
        }
        if lower.contains("derecha cerrada") || lower.contains("fuerte a la derecha") {
            return .sharpRight
        }
        if lower.contains("ligeramente a la izquierda") || lower.contains("mantente a la izquierda") || lower.contains("slight left") {
            return .slightLeft
        }
        if lower.contains("ligeramente a la derecha") || lower.contains("mantente a la derecha") || lower.contains("slight right") {
            return .slightRight
        }
        if lower.contains("izquierda") || lower.contains("left") {
            return .left
        }
        if lower.contains("derecha") || lower.contains("right") {
            return .right
        }
        if lower.contains("inicia") || lower.contains("sal ") || lower.contains("depart") {
            return .depart
        }
        return .straight
    }
}

/// A single turn-by-turn navigation instruction.
struct TurnInstruction: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var instruction: String
    var distanceMeters: Double
    var maneuver: ManeuverType
    var anchorPoint: GeoPoint

    init(
        id: UUID = UUID(),
        instruction: String,
        distanceMeters: Double,
        maneuver: ManeuverType,
        anchorPoint: GeoPoint
    ) {
        self.id = id
        self.instruction = instruction
        self.distanceMeters = distanceMeters
        self.maneuver = maneuver
        self.anchorPoint = anchorPoint
    }
}

/// Saved route with ordered stops, polyline geometry, and turn-by-turn steps.
struct PlannedRoute: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var notes: String
    var waypoints: [Waypoint]
    var polyline: [GeoPoint]
    var instructions: [TurnInstruction]
    var totalDistanceMeters: Double
    var expectedDurationSeconds: TimeInterval
    var isFavorite: Bool
    var createdAt: Date
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        name: String,
        notes: String = "",
        waypoints: [Waypoint],
        polyline: [GeoPoint],
        instructions: [TurnInstruction],
        totalDistanceMeters: Double,
        expectedDurationSeconds: TimeInterval,
        isFavorite: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        needsSync: Bool = true
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.waypoints = waypoints
        self.polyline = polyline
        self.instructions = instructions
        self.totalDistanceMeters = totalDistanceMeters
        self.expectedDurationSeconds = expectedDurationSeconds
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.needsSync = needsSync
    }

    var originName: String {
        waypoints.first?.name ?? "Origen"
    }

    var destinationName: String {
        waypoints.last?.name ?? "Destino"
    }

    var intermediateStopsCount: Int {
        max(0, waypoints.count - 2)
    }

    /// Reference fuel estimate in liters for a given efficiency (km/L).
    func estimatedFuelLiters(kmPerLiter: Double) -> Double {
        guard kmPerLiter > 0 else { return 0 }
        return (totalDistanceMeters / 1000.0) / kmPerLiter
    }
}

/// Categories of roadside points of interest available on the map.
enum POICategory: String, CaseIterable, Identifiable, Sendable {
    case fuel
    case food
    case atm
    case pharmacy

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fuel: return "Gasolineras"
        case .food: return "Comida"
        case .atm: return "Cajeros"
        case .pharmacy: return "Farmacias"
        }
    }

    var searchQuery: String {
        switch self {
        case .fuel: return "gasolinera"
        case .food: return "restaurante"
        case .atm: return "cajero automático"
        case .pharmacy: return "farmacia"
        }
    }

    var systemImage: String {
        switch self {
        case .fuel: return "fuelpump.fill"
        case .food: return "fork.knife"
        case .atm: return "banknote.fill"
        case .pharmacy: return "cross.case.fill"
        }
    }
}

/// Search result representing a nearby point of interest.
struct POIItem: Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var address: String
    var category: POICategory
    var point: GeoPoint

    init(
        id: UUID = UUID(),
        name: String,
        address: String,
        category: POICategory,
        point: GeoPoint
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.category = category
        self.point = point
    }
}
