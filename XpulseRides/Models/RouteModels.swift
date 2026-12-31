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

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = ManeuverType(rawValue: raw) ?? .straight
    }

    /// Ordered 20 symbols matching the Hero RideGuide "Glosario de Símbolos" screenshots.
    static let glossaryOrder: [ManeuverType] = [
        .arrive,
        .forkLeft,
        .forkRight,
        .keepLeft,
        .keepRight,
        .merge,
        .rampLeft,
        .rampRight,
        .roundaboutLeft,
        .roundaboutRight,
        .straight,
        .left,
        .right,
        .sharpLeft,
        .sharpRight,
        .slightLeft,
        .slightRight,
        .uTurnLeft,
        .uTurnRight,
        .reroute
    ]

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
        case .sharpLeft: return "arrow.down.left"
        case .slightRight: return "arrow.up.right"
        case .right: return "arrow.turn.up.right"
        case .sharpRight: return "arrow.down.right"
        case .forkLeft: return "arrow.triangle.branch"
        case .forkRight: return "arrow.triangle.branch"
        case .keepLeft: return "arrow.left"
        case .keepRight: return "arrow.right"
        case .merge: return "arrow.triangle.merge"
        case .rampLeft: return "arrow.up.left"
        case .rampRight: return "arrow.up.right"
        case .roundabout, .roundaboutLeft, .roundaboutRight: return "arrow.triangle.2.circlepath"
        case .uTurn: return "arrow.uturn.down"
        case .uTurnLeft: return "arrow.uturn.left"
        case .uTurnRight: return "arrow.uturn.right"
        case .reroute: return "arrow.counterclockwise.circle.fill"
        case .arrive: return "flag.checkered"
        }
    }

    /// Infers a maneuver icon from a localized turn instruction string returned by MapKit,
    /// optionally refined with the geometric signed turn angle (degrees: negative = left, positive = right).
    static func infer(from instruction: String, turnAngleDegrees: Double? = nil) -> ManeuverType {
        let lower = instruction
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_CO"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let mentionsLeft = lower.contains("izquierda") || lower.contains("left")
        let mentionsRight = lower.contains("derecha") || lower.contains("right")

        if lower.contains("sentido equivocado")
            || lower.contains("recalcul")
            || lower.contains("fuera de ruta")
            || lower.contains("reroute")
            || lower.contains("wrong way") {
            return .reroute
        }
        if lower.contains("destino")
            || lower.contains("llegaste")
            || lower.contains("llegar")
            || lower.contains("parada intermedia")
            || lower.contains("arrive") {
            return .arrive
        }
        if lower.contains("glorieta") || lower.contains("rotonda") || lower.contains("roundabout") {
            if mentionsLeft { return .roundaboutLeft }
            if mentionsRight { return .roundaboutRight }
            return .roundabout
        }
        if lower.contains("vuelta en u")
            || lower.contains("giro en u")
            || lower.contains("en u")
            || lower.contains("retorno")
            || lower.contains("media vuelta")
            || lower.contains("da la vuelta")
            || lower.contains("u-turn")
            || lower.contains("make a u") {
            if mentionsRight { return .uTurnRight }
            if mentionsLeft { return .uTurnLeft }
            if let angle = turnAngleDegrees {
                return angle >= 0 ? .uTurnRight : .uTurnLeft
            }
            return .uTurn
        }
        if lower.contains("bifurcacion") || lower.contains("vifurcacion") || lower.contains("fork") || lower.contains("ramal") || lower.contains("divide") {
            if mentionsLeft { return .forkLeft }
            if mentionsRight { return .forkRight }
            if let angle = turnAngleDegrees {
                return angle < 0 ? .forkLeft : .forkRight
            }
            return .forkRight
        }
        if lower.contains("rampa")
            || lower.contains("ramp")
            || lower.contains("toma la salida")
            || lower.contains("toma el desvio")
            || lower.contains("take exit")
            || lower.contains("exit onto")
            || lower.contains("exit toward")
            || (lower.contains("salida") && (mentionsLeft || mentionsRight)) {
            if mentionsLeft { return .rampLeft }
            if mentionsRight { return .rampRight }
            if let angle = turnAngleDegrees {
                return angle < 0 ? .rampLeft : .rampRight
            }
            return .rampRight
        }
        if lower.contains("incorporate")
            || lower.contains("incorporacion")
            || lower.contains("unete")
            || lower.contains("unirse")
            || lower.contains("merge")
            || lower.contains("empate")
            || lower.contains("enlaz") {
            return .merge
        }
        if lower.contains("mantente")
            || lower.contains("mantengase")
            || lower.contains("conserva")
            || lower.contains("permanece")
            || lower.contains("carril")
            || lower.contains("keep") {
            if mentionsLeft { return .keepLeft }
            if mentionsRight { return .keepRight }
            return .straight
        }
        if lower.contains("izquierda cerrada") || lower.contains("fuerte a la izquierda") || lower.contains("pronunciada a la izquierda") || lower.contains("sharp left") {
            return .sharpLeft
        }
        if lower.contains("derecha cerrada") || lower.contains("fuerte a la derecha") || lower.contains("pronunciada a la derecha") || lower.contains("sharp right") {
            return .sharpRight
        }
        if lower.contains("ligeramente a la izquierda") || lower.contains("levemente a la izquierda") || lower.contains("slight left") || lower.contains("bear left") {
            return .slightLeft
        }
        if lower.contains("ligeramente a la derecha") || lower.contains("levemente a la derecha") || lower.contains("slight right") || lower.contains("bear right") {
            return .slightRight
        }

        let mentionsStraight = lower.contains("recto")
            || lower.contains("derecho")
            || lower.contains("straight")
            || lower.contains("continua por")
            || lower.contains("sigue por")
            || lower.contains("sigue adelante")
            || lower.contains("avanza por")
            || lower.contains("continue on")
            || lower.contains("proceed")

        if mentionsStraight && !mentionsLeft && !mentionsRight {
            if let angle = turnAngleDegrees {
                return refineWithAngle(base: .straight, angle: angle)
            }
            return .straight
        }
        if mentionsLeft && !mentionsRight {
            if let angle = turnAngleDegrees {
                return refineTurn(isLeft: true, absAngle: abs(angle))
            }
            return .left
        }
        if mentionsRight && !mentionsLeft {
            if let angle = turnAngleDegrees {
                return refineTurn(isLeft: false, absAngle: abs(angle))
            }
            return .right
        }
        if lower.contains("inicia") || lower.contains("dirigete") || lower.hasPrefix("sal ") || lower.contains("depart") || lower.contains("head ") {
            if let angle = turnAngleDegrees, abs(angle) >= 28 {
                return refineWithAngle(base: .straight, angle: angle)
            }
            return .depart
        }
        if let angle = turnAngleDegrees {
            return refineWithAngle(base: .straight, angle: angle)
        }
        return .straight
    }

    private static func refineTurn(isLeft: Bool, absAngle: Double) -> ManeuverType {
        if absAngle >= 155 {
            return isLeft ? .uTurnLeft : .uTurnRight
        }
        if absAngle >= 122 {
            return isLeft ? .sharpLeft : .sharpRight
        }
        if absAngle > 0 && absAngle <= 42 {
            return isLeft ? .slightLeft : .slightRight
        }
        return isLeft ? .left : .right
    }

    private static func refineWithAngle(base: ManeuverType, angle: Double) -> ManeuverType {
        let absAngle = abs(angle)
        if absAngle < 25 {
            return base
        }
        return refineTurn(isLeft: angle < 0, absAngle: absAngle)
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
