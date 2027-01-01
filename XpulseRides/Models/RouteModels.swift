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

/// A single turn-by-turn navigation instruction anchored to the maneuver coordinate along the route.
struct TurnInstruction: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var instruction: String
    var distanceMeters: Double
    var maneuver: ManeuverType
    var anchorPoint: GeoPoint
    /// Cumulative distance in meters along the route polyline from origin to `anchorPoint`.
    var distanceAlongRouteMeters: Double?

    init(
        id: UUID = UUID(),
        instruction: String,
        distanceMeters: Double,
        maneuver: ManeuverType,
        anchorPoint: GeoPoint,
        distanceAlongRouteMeters: Double? = nil
    ) {
        self.id = id
        self.instruction = instruction
        self.distanceMeters = distanceMeters
        self.maneuver = maneuver
        self.anchorPoint = anchorPoint
        self.distanceAlongRouteMeters = distanceAlongRouteMeters
    }
}

/// Saved route with ordered stops, polyline geometry, and turn-by-turn steps.
struct PlannedRoute: Codable, Identifiable, Hashable, Sendable {
    /// Version 2 anchors every instruction at the maneuver coordinate (`step.polyline.last`)
    /// with cumulative `distanceAlongRouteMeters` computed along `polyline`.
    static let currentAnchorVersion = 2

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
    var instructionsAnchorVersion: Int?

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
        needsSync: Bool = true,
        instructionsAnchorVersion: Int? = PlannedRoute.currentAnchorVersion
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
        self.instructionsAnchorVersion = instructionsAnchorVersion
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

    /// Returns a copy whose instruction anchors and cumulative route distances match v2 semantics
    /// (maneuver anchored at the end of its approach segment). Automatically upgrades legacy saved routes.
    func withNormalizedNavigationAnchors() -> PlannedRoute {
        guard !instructions.isEmpty else { return self }

        let allHaveRouteDistances = instructions.allSatisfy { $0.distanceAlongRouteMeters != nil }
        if instructionsAnchorVersion == Self.currentAnchorVersion && allHaveRouteDistances {
            return self
        }

        var normalized = self
        var steps = instructions

        // If a v2 route is only missing cached cumulative distances, project its anchors monotonically.
        if instructionsAnchorVersion == Self.currentAnchorVersion && polyline.count > 1 {
            let cumulative = GeoPoint.cumulativeDistances(of: polyline)
            var searchStartSeg = 0
            for idx in steps.indices {
                if let proj = GeoPoint.project(
                    point: steps[idx].anchorPoint,
                    ontoPolyline: polyline,
                    cumulativeDistances: cumulative,
                    startSegmentIndex: searchStartSeg
                ) {
                    steps[idx].distanceAlongRouteMeters = proj.distanceAlongRouteMeters
                    searchStartSeg = proj.segmentIndex
                }
            }
            normalized.instructions = steps
            return normalized
        }

        // Legacy routes saved before v2 stored `step.polyline.first` and appended a duplicate 0m arrival step.
        if steps.count >= 2,
           steps[steps.count - 1].maneuver == .arrive,
           steps[steps.count - 2].maneuver == .arrive,
           steps[steps.count - 1].distanceMeters <= 1 {
            let namedArrival = steps.removeLast()
            steps[steps.count - 1].instruction = namedArrival.instruction
        }

        let cumulative = GeoPoint.cumulativeDistances(of: polyline)
        let polylineLength = cumulative.last ?? 0
        let totalStepDist = steps.reduce(0.0) { $0 + max(0, $1.distanceMeters) }
        let scale = (polylineLength > 0 && totalStepDist > 0) ? (polylineLength / totalStepDist) : 1.0

        var runningDist = 0.0
        for idx in steps.indices {
            runningDist += max(0, steps[idx].distanceMeters) * scale
            let isLast = (idx == steps.count - 1)
            if polyline.count > 1 {
                let targetDist = isLast ? polylineLength : min(polylineLength, runningDist)
                steps[idx].distanceAlongRouteMeters = targetDist
                if let anchored = GeoPoint.point(alongPolyline: polyline, atDistance: targetDist) {
                    steps[idx].anchorPoint = anchored
                }
            } else {
                steps[idx].distanceAlongRouteMeters = runningDist
            }
        }

        normalized.instructions = steps
        normalized.instructionsAnchorVersion = Self.currentAnchorVersion
        return normalized
    }
}

/// Snapshot produced by `NavigationProgressTracker` for each incoming GPS sample.
struct NavigationProgressSnapshot: Equatable, Sendable {
    let stepIndex: Int
    let matchedSegmentIndex: Int
    let distanceToNextTurnMeters: Double
    let remainingDistanceMeters: Double
    let distanceFromPolylineMeters: Double
    let hasArrived: Bool
}

/// Pure, monotonic turn-by-turn progress matcher anchored to route polyline geometry.
enum NavigationProgressTracker {
    static let passBeyondManeuverMeters: Double = 10.0
    static let onRouteMatchRadiusMeters: Double = 45.0
    static let tightVertexAdvanceRadiusMeters: Double = 12.0
    static let arrivalRadiusMeters: Double = 25.0
    static let localSearchForwardSegments: Int = 40
    static let localFallbackThresholdMeters: Double = 60.0

    static func evaluate(
        sample: GeoPoint,
        route: PlannedRoute,
        cumulativePolylineDistances cachedCumulative: [Double]? = nil,
        currentStepIndex: Int,
        lastMatchedSegmentIndex: Int
    ) -> NavigationProgressSnapshot {
        let steps = route.instructions
        guard !steps.isEmpty else {
            return NavigationProgressSnapshot(
                stepIndex: 0,
                matchedSegmentIndex: 0,
                distanceToNextTurnMeters: 0,
                remainingDistanceMeters: 0,
                distanceFromPolylineMeters: .infinity,
                hasArrived: false
            )
        }

        let clampedCurrent = min(max(0, currentStepIndex), steps.count - 1)
        let polyline = route.polyline
        let cumulative = cachedCumulative ?? GeoPoint.cumulativeDistances(of: polyline)
        let polylineLength = cumulative.last ?? 0

        // Match the rider forward from the last matched segment so self-overlapping return legs
        // stay locked onto the current leg (falling back globally if the rider moves > 60 m away).
        let projection: GeoPoint.PolylineProjection?
        if polyline.count > 1 {
            let localStart = min(max(0, lastMatchedSegmentIndex), polyline.count - 2)
            let localEnd = min(polyline.count - 2, localStart + localSearchForwardSegments)
            let localProj = GeoPoint.project(
                point: sample,
                ontoPolyline: polyline,
                cumulativeDistances: cumulative,
                startSegmentIndex: localStart,
                endSegmentIndex: localEnd
            )
            if let localProj, localProj.distanceFromPolylineMeters <= localFallbackThresholdMeters {
                projection = localProj
            } else {
                projection = GeoPoint.project(
                    point: sample,
                    ontoPolyline: polyline,
                    cumulativeDistances: cumulative
                )
            }
        } else {
            projection = nil
        }

        let matchedSeg = projection?.segmentIndex ?? 0
        let riderAlong = projection?.distanceAlongRouteMeters ?? 0
        let distFromPolyline = projection?.distanceFromPolylineMeters ?? sample.distance(to: steps[clampedCurrent].anchorPoint)
        let isOnRoute = distFromPolyline <= onRouteMatchRadiusMeters

        var stepIdx = clampedCurrent
        if let proj = projection {
            // Only advance when the rider is actually on the route and has passed the maneuver anchor
            // (never auto-skip step 0 while parked short of the first turn).
            while stepIdx < steps.count - 1 {
                let step = steps[stepIdx]
                let stepAlong = step.distanceAlongRouteMeters ?? polylineLength
                let passedAlong = isOnRoute && (riderAlong >= stepAlong + passBeyondManeuverMeters)
                let cutCorner = isOnRoute
                    && sample.distance(to: step.anchorPoint) < tightVertexAdvanceRadiusMeters
                    && riderAlong >= max(0, stepAlong - 2.0)

                if passedAlong || cutCorner {
                    stepIdx += 1
                } else {
                    break
                }
            }

            let activeStep = steps[stepIdx]
            let activeAlong = activeStep.distanceAlongRouteMeters ?? polylineLength
            let beforeStartBonus = (proj.segmentIndex == 0 && proj.segmentFraction == 0 && distFromPolyline > 20)
                ? distFromPolyline
                : 0
            let distToTurn = max(0, activeAlong - riderAlong) + beforeStartBonus
            let remaining = max(0, polylineLength - riderAlong) + beforeStartBonus
            let arrived = (stepIdx == steps.count - 1)
                && (remaining < arrivalRadiusMeters || sample.distance(to: activeStep.anchorPoint) < arrivalRadiusMeters)

            return NavigationProgressSnapshot(
                stepIndex: stepIdx,
                matchedSegmentIndex: matchedSeg,
                distanceToNextTurnMeters: distToTurn,
                remainingDistanceMeters: remaining,
                distanceFromPolylineMeters: distFromPolyline,
                hasArrived: arrived
            )
        }

        // Fallback when route polyline geometry is unavailable (e.g. legacy synthetic routes).
        while stepIdx < steps.count - 1,
              sample.distance(to: steps[stepIdx].anchorPoint) < tightVertexAdvanceRadiusMeters {
            stepIdx += 1
        }
        let activeStep = steps[stepIdx]
        let distToTurn = sample.distance(to: activeStep.anchorPoint)
        var remaining = distToTurn
        if stepIdx + 1 < steps.count {
            for idx in (stepIdx + 1)..<steps.count {
                remaining += max(0, steps[idx].distanceMeters)
            }
        }
        let arrived = (stepIdx == steps.count - 1) && (distToTurn < arrivalRadiusMeters)
        return NavigationProgressSnapshot(
            stepIndex: stepIdx,
            matchedSegmentIndex: 0,
            distanceToNextTurnMeters: distToTurn,
            remainingDistanceMeters: remaining,
            distanceFromPolylineMeters: distFromPolyline,
            hasArrived: arrived
        )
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
