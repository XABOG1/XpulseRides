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

/// Normalized turn maneuver types matching the full Hero RideGuide symbol glossary (20 icons)
/// while keeping legacy enum raw values intact for saved routes.
enum ManeuverType: String, Codable, CaseIterable, Sendable {
    case depart
    case straight
    case slightLeft
    case left
    case sharpLeft
    case slightRight
    case right
    case sharpRight
    case forkLeft
    case forkRight
    case keepLeft
    case keepRight
    case merge
    case rampLeft
    case rampRight
    case roundabout
    case roundaboutLeft
    case roundaboutRight
    case uTurn
    case uTurnLeft
    case uTurnRight
    case reroute
    case arrive

    var displayName: String {
        switch self {
        case .depart: return "Inicio"
        case .straight: return "Recto"
        case .slightLeft: return "Gire ligeramente a la izquierda"
        case .left: return "Girar a la izquierda"
        case .sharpLeft: return "Gire cerrado a la izquierda"
        case .slightRight: return "Gire ligeramente a la derecha"
        case .right: return "Girar a la derecha"
        case .sharpRight: return "Gire cerrado a la derecha"
        case .forkLeft: return "Bifurcación hacia la izquierda"
        case .forkRight: return "Bifurcación hacia la derecha"
        case .keepLeft: return "Manténgase a la izquierda"
        case .keepRight: return "Manténgase a la derecha"
        case .merge: return "Unirse"
        case .rampLeft: return "Rampa a la izquierda"
        case .rampRight: return "Rampa a la derecha"
        case .roundabout: return "Rotonda"
        case .roundaboutLeft: return "Rotonda a la izquierda"
        case .roundaboutRight: return "Rotonda a la derecha"
        case .uTurn: return "Giro en U"
        case .uTurnLeft: return "Giro en U a la izquierda"
        case .uTurnRight: return "Giro en U a la derecha"
        case .reroute: return "Sentido equivocado / Recalcular"
        case .arrive: return "Destino alcanzado"
        }
    }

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
        case .forkLeft: return "arrow.triangle.branch"
        case .forkRight: return "arrow.triangle.branch"
        case .keepLeft: return "arrow.left"
        case .keepRight: return "arrow.right"
        case .merge: return "arrow.triangle.merge"
        case .rampLeft: return "arrow.up.and.line.horizontal.and.arrow.down"
        case .rampRight: return "arrow.up.and.line.horizontal.and.arrow.down"
        case .roundabout, .roundaboutLeft, .roundaboutRight: return "arrow.triangle.2.circlepath"
        case .uTurn, .uTurnLeft, .uTurnRight: return "arrow.uturn.down"
        case .reroute: return "arrow.counterclockwise.circle.fill"
        case .arrive: return "flag.checkered"
        }
    }

    /// Infers a maneuver icon from a localized turn instruction string returned by MapKit.
    static func infer(from instruction: String) -> ManeuverType {
        let lower = instruction
            .folding(options: .diacriticInsensitive, locale: nil)
            .lowercased()

        if lower.contains("sentido equivocado") || lower.contains("recalculando") || lower.contains("reroute") || lower.contains("wrong way") {
            return .reroute
        }
        if lower.contains("destino") || lower.contains("lleg") || lower.contains("arrive") {
            return .arrive
        }
        if lower.contains("glorieta") || lower.contains("rotonda") || lower.contains("roundabout") {
            if lower.contains("izquierda") || lower.contains("left") {
                return .roundaboutLeft
            }
            if lower.contains("derecha") || lower.contains("right") {
                return .roundaboutRight
            }
            return .roundabout
        }
        if lower.contains("vuelta en u") || lower.contains("giro en u") || lower.contains("retorno") || lower.contains("u-turn") {
            if lower.contains("derecha") || lower.contains("right") {
                return .uTurnRight
            }
            if lower.contains("izquierda") || lower.contains("left") {
                return .uTurnLeft
            }
            return .uTurn
        }
        if lower.contains("bifurcacion") || lower.contains("vifurcacion") || lower.contains("fork") {
            if lower.contains("izquierda") || lower.contains("left") {
                return .forkLeft
            }
            if lower.contains("derecha") || lower.contains("right") {
                return .forkRight
            }
        }
        if lower.contains("rampa") || lower.contains("ramp") || lower.contains("toma la salida") || lower.contains("take exit") {
            if lower.contains("izquierda") || lower.contains("left") {
                return .rampLeft
            }
            if lower.contains("derecha") || lower.contains("right") {
                return .rampRight
            }
        }
        if lower.contains("incorporate") || lower.contains("unete") || lower.contains("unirse") || lower.contains("merge") {
            return .merge
        }
        if lower.contains("keep left") || lower.contains("carril izquierdo") || lower.contains("permanece a la izquierda") {
            return .keepLeft
        }
        if lower.contains("keep right") || lower.contains("carril derecho") || lower.contains("permanece a la derecha") {
            return .keepRight
        }
        if lower.contains("izquierda cerrada") || lower.contains("fuerte a la izquierda") || lower.contains("sharp left") {
            return .sharpLeft
        }
        if lower.contains("derecha cerrada") || lower.contains("fuerte a la derecha") || lower.contains("sharp right") {
            return .sharpRight
        }
        if lower.contains("ligeramente a la izquierda") || lower.contains("mantente a la izquierda") || lower.contains("mantengase a la izquierda") || lower.contains("slight left") {
            return .slightLeft
        }
        if lower.contains("ligeramente a la derecha") || lower.contains("mantente a la derecha") || lower.contains("mantengase a la derecha") || lower.contains("slight right") {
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
