import AuthenticationServices
import Combine
import CoreLocation
import Foundation
import MapKit
import SwiftUI

enum AppTab: Hashable {
    case map
    case routes
    case history
    case motorcycle
}

/// Context-aware alert model so non-Bluetooth errors don't show an irrelevant "Ir a Moto" button.
struct AppAlert: Identifiable {
    enum ActionKind {
        case openMotorcycleTab
        case openSettings
    }

    let id = UUID()
    let title: String
    let message: String
    var actionTitle: String? = nil
    var actionKind: ActionKind? = nil
}

/// Central application coordinator connecting location, routing, BLE dashboard, trip recording, and sync.
@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .map
    @Published var showAccountSheet = false

    @Published private(set) var savedRoutes: [PlannedRoute] = []
    @Published private(set) var recordedTrips: [RecordedTrip] = []
    @Published var settings: RiderSettings
    @Published private(set) var session: AuthSession?
    @Published private(set) var syncStatus: SyncStatus = .localOnly

    // Active navigation state
    @Published private(set) var activeRoute: PlannedRoute?
    @Published private(set) var currentStepIndex: Int = 0
    @Published private(set) var distanceToNextTurnMeters: Double = 0
    @Published private(set) var remainingDistanceMeters: Double = 0
    @Published private(set) var remainingDurationSeconds: TimeInterval = 0
    @Published private(set) var isOffRoute: Bool = false
    @Published private(set) var isRecalculatingRoute: Bool = false
    @Published private(set) var distanceFromRouteMeters: Double = 0
    @Published var draftPreviewRoute: PlannedRoute?
    @Published var currentMapRegion: MKCoordinateRegion?

    // UI feedback
    @Published var toastMessage: String?
    @Published var alert: AppAlert?

    let store: LocalStore
    let locationService = LocationService()
    let routingService = RoutingService()
    let bluetoothService: DashboardBluetoothService
    let recorderService = TripRecorderService()
    let voiceService = VoiceGuidanceService()
    let lockScreenService = LockScreenNavigationService()
    let notificationBridge = NotificationBridgeService()
    let authService = AuthService()
    let syncService = CloudSyncService()

    private var cancellables = Set<AnyCancellable>()
    private var toastDismissTask: Task<Void, Never>?
    private var rerouteTask: Task<Void, Never>?
    private var offRouteSampleCount: Int = 0
    private var offRouteStartedAt: Date?
    private var nextWaypointIndex: Int = 1
    private var lastRerouteAttemptAt: Date?
    private var cachedPolylineCumulativeDistances: [Double] = []
    private var lastMatchedSegmentIndex: Int = 0
    private var hasAppeared = false

    private static let straightStretchThresholdMeters: Double = 250
    private static let maxAccuracyForRerouteMeters: Double = 85
    private static let immediateRerouteThresholdMeters: Double = 95
    private static let returnToRouteThresholdMeters: Double = 30
    private static let minOffRouteSamples: Int = 2
    private static let minOffRouteDwellSeconds: TimeInterval = 3.0
    private static let rerouteCooldownSeconds: TimeInterval = 10
    private static let waypointReachedRadiusMeters: Double = 55

    init(store: LocalStore = LocalStore()) {
        self.store = store
        let loadedSettings = store.loadSettings()
        self.settings = loadedSettings
        self.savedRoutes = store.loadRoutes().sorted { $0.updatedAt > $1.updatedAt }
        self.recordedTrips = store.loadTrips().sorted { $0.startedAt > $1.startedAt }
        self.session = store.loadSession()
        self.bluetoothService = DashboardBluetoothService(protocolConfig: loadedSettings.bleConfig)
        self.voiceService.isEnabled = loadedSettings.voiceGuidanceEnabled
        self.syncStatus = (self.session != nil && AppConfig.isCloudConfigured) ? .idle : .localOnly

        bindServices()
    }

    private func bindServices() {
        locationService.onLocationSample = { [weak self] sample in
            self?.handleLocationSample(sample)
        }

        bluetoothService.onConnectionChanged = { [weak self] connected, isSimulated in
            self?.handleDashboardConnectionChange(connected: connected, isSimulated: isSimulated)
        }

        bluetoothService.onProtocolConfigUpdated = { [weak self] updatedConfig in
            guard let self else { return }
            self.settings.bleConfig = updatedConfig
            self.persistSettings()
        }

        notificationBridge.onAlertChanged = { [weak self] alert in
            guard let self else { return }
            if alert == nil {
                self.bluetoothService.clearNotificationAlert()
            }
            if self.isNavigating {
                self.updateLockScreenState(force: true)
            }
        }

        // Forward nested ObservableObject changes cleanly for SwiftUI views.
        bluetoothService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        recorderService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        locationService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        notificationBridge.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func onAppear() {
        guard !hasAppeared else { return }
        hasAppeared = true
        locationService.requestWhenInUseAuthorization()
        locationService.startUpdating()

        if settings.bleConfig.autoReconnect, settings.bleConfig.lastDeviceId != nil {
            bluetoothService.reconnectLastDevice()
        }
    }

    func setMapStyle(_ style: OSMMapStyle) {
        guard settings.mapStyle != style else { return }
        settings.mapStyle = style
        persistSettings()
    }

    // MARK: - Navigation & Free Ride

    var isNavigating: Bool {
        activeRoute != nil
    }

    /// Upcoming maneuver instruction anchored to its exact turn coordinate along the route.
    var currentInstruction: TurnInstruction? {
        guard let route = activeRoute, !route.instructions.isEmpty else { return nil }
        let safeIndex = min(max(0, currentStepIndex), route.instructions.count - 1)
        return route.instructions[safeIndex]
    }

    /// True when the rider is riding straight far from the next turn and should see "Recto" (`G`)
    /// before switching to the upcoming turn arrow.
    var isShowingStraightStretch: Bool {
        guard settings.showStraightWhenFar, !isOffRoute, !isRecalculatingRoute else { return false }
        guard let upcoming = currentInstruction else { return false }
        guard distanceToNextTurnMeters > Self.straightStretchThresholdMeters else { return false }
        switch upcoming.maneuver {
        case .arrive, .depart, .roundabout, .roundaboutLeft, .roundaboutRight, .reroute:
            return false
        default:
            return true
        }
    }

    /// Maneuver symbol actively presented in the app, on the Lock Screen, and sent to the Hero Xpulse 200 dashboard.
    var displayedManeuver: ManeuverType {
        if isOffRoute || isRecalculatingRoute {
            return .reroute
        }
        if isShowingStraightStretch {
            return .straight
        }
        return currentInstruction?.maneuver ?? .straight
    }

    /// Primary instruction text matching `displayedManeuver`.
    var displayedInstructionText: String {
        if isRecalculatingRoute {
            return "Recalculando nueva ruta..."
        }
        if isOffRoute {
            return "Fuera de ruta (\(RideFormatters.distance(meters: distanceFromRouteMeters)))"
        }
        guard let upcoming = currentInstruction else {
            return "Continúa por la ruta"
        }
        if isShowingStraightStretch {
            return "Continúa recto"
        }
        return upcoming.instruction
    }

    /// Secondary preview shown while cruising straight so the rider knows what turn comes next.
    var nextTurnPreviewText: String? {
        guard isShowingStraightStretch, let upcoming = currentInstruction else { return nil }
        return upcoming.instruction
    }

    @discardableResult
    func startNavigation(route: PlannedRoute) -> Bool {
        if settings.requireDashboardToStartRoute && !bluetoothService.connectionState.isConnected {
            alert = AppAlert(
                title: "Tablero no conectado",
                message: "Para iniciar una ruta necesitas conectar el tablero de tu Xpulse 200 (o activar el modo Simulador en la pestaña Moto).",
                actionTitle: "Ir a Moto",
                actionKind: .openMotorcycleTab
            )
            return false
        }

        guard !route.instructions.isEmpty else {
            alert = AppAlert(
                title: "Ruta incompleta",
                message: "Esta ruta no tiene indicaciones de giro válidas. Recalcúlala antes de iniciar."
            )
            return false
        }

        // If a free-ride auto-recording is running, finalize it before switching to guided navigation.
        if recorderService.isRecording && recorderService.currentMode == .freeRide {
            _ = finalizeActiveRecording(silent: true)
        }

        let normalizedRoute = route.withNormalizedNavigationAnchors()
        let cumulative = GeoPoint.cumulativeDistances(of: normalizedRoute.polyline)

        rerouteTask?.cancel()
        rerouteTask = nil
        offRouteSampleCount = 0
        offRouteStartedAt = nil
        lastRerouteAttemptAt = nil
        isOffRoute = false
        isRecalculatingRoute = false
        distanceFromRouteMeters = 0
        nextWaypointIndex = normalizedRoute.waypoints.count > 1 ? 1 : 0
        cachedPolylineCumulativeDistances = cumulative
        lastMatchedSegmentIndex = 0

        activeRoute = normalizedRoute
        draftPreviewRoute = nil
        currentStepIndex = 0

        let polylineLen = cumulative.last ?? 0
        let baseDistance = polylineLen > 0 ? polylineLen : normalizedRoute.totalDistanceMeters

        if let currentLoc = locationService.currentLocation {
            let initialSnapshot = NavigationProgressTracker.evaluate(
                sample: GeoPoint(location: currentLoc),
                route: normalizedRoute,
                cumulativePolylineDistances: cumulative,
                currentStepIndex: 0,
                lastMatchedSegmentIndex: 0
            )
            currentStepIndex = initialSnapshot.stepIndex
            lastMatchedSegmentIndex = initialSnapshot.matchedSegmentIndex
            distanceToNextTurnMeters = initialSnapshot.distanceToNextTurnMeters
            remainingDistanceMeters = initialSnapshot.remainingDistanceMeters
            let ratio = baseDistance > 0 ? min(1.0, max(0.0, initialSnapshot.remainingDistanceMeters / baseDistance)) : 0
            remainingDurationSeconds = normalizedRoute.expectedDurationSeconds * ratio
        } else {
            let firstStep = normalizedRoute.instructions[0]
            remainingDistanceMeters = baseDistance
            remainingDurationSeconds = normalizedRoute.expectedDurationSeconds
            distanceToNextTurnMeters = firstStep.distanceAlongRouteMeters ?? firstStep.distanceMeters
        }

        voiceService.reset()
        voiceService.isEnabled = settings.voiceGuidanceEnabled
        locationService.requestAlwaysAuthorization()
        locationService.setHighAccuracyBackgroundTracking(true)
        recorderService.start(mode: .guided, title: normalizedRoute.name, routeId: normalizedRoute.id)

        if let first = currentInstruction {
            pushDashboardFrame(instruction: first, distanceToTurn: distanceToNextTurnMeters)
            voiceService.announce(stepId: first.id, instruction: first.instruction, distanceMeters: distanceToNextTurnMeters)
        }

        lockScreenService.start(
            routeName: normalizedRoute.name,
            initialState: buildLockScreenState(),
            enabled: settings.showLockScreenNavigation
        )

        selectedTab = .map
        showToast("Navegación iniciada: \(normalizedRoute.name)")
        return true
    }

    func stopNavigation(arrived: Bool = false) {
        guard activeRoute != nil else { return }
        rerouteTask?.cancel()
        rerouteTask = nil
        offRouteSampleCount = 0
        offRouteStartedAt = nil
        lastRerouteAttemptAt = nil
        isOffRoute = false
        isRecalculatingRoute = false
        distanceFromRouteMeters = 0
        nextWaypointIndex = 1
        cachedPolylineCumulativeDistances = []
        lastMatchedSegmentIndex = 0

        let savedTrip = finalizeActiveRecording(silent: true)
        activeRoute = nil
        currentStepIndex = 0
        distanceToNextTurnMeters = 0
        remainingDistanceMeters = 0
        remainingDurationSeconds = 0
        voiceService.reset()
        lockScreenService.stop()
        bluetoothService.send(.idle)

        if let savedTrip {
            let prefix = arrived ? "¡Llegaste! " : ""
            showToast("\(prefix)Viaje guardado (\(RideFormatters.distance(meters: savedTrip.stats.distanceMeters)))")
        } else if arrived {
            showToast("¡Llegaste a tu destino!")
        }

        if bluetoothService.connectionState.isConnected && settings.autoRecordFreeRideWhenConnected {
            recorderService.start(mode: .freeRide, title: "Trayecto libre \(RideFormatters.dateTime(Date()))")
        } else {
            locationService.setHighAccuracyBackgroundTracking(false)
        }
    }

    /// Forces an immediate route recalculation from the rider's current GPS position.
    func manualReroute() {
        guard let route = activeRoute else { return }
        guard let location = locationService.currentLocation else {
            showToast("Esperando señal GPS para recalcular...")
            return
        }
        recalculateActiveRoute(from: GeoPoint(location: location), route: route)
    }

    func toggleVoiceGuidance() {
        settings.voiceGuidanceEnabled.toggle()
        voiceService.isEnabled = settings.voiceGuidanceEnabled
        if !settings.voiceGuidanceEnabled {
            voiceService.reset()
        }
        persistSettings()
    }

    // MARK: - WhatsApp / Notification Bridge

    func handleIncomingURL(_ url: URL) {
        guard let parsed = NotificationBridgeService.parseAlert(from: url) else { return }
        handleNotificationAlert(parsed)
    }

    func handleNotificationAlert(_ alert: DashboardNotificationAlert) {
        switch alert.app {
        case .whatsapp:
            guard settings.forwardWhatsAppNotifications else { return }
        case .whatsappBusiness:
            guard settings.forwardWhatsAppBusinessNotifications else { return }
        case .call, .generic:
            break
        }

        notificationBridge.emit(alert)
        bluetoothService.sendNotificationAlert(alert)
        showToast("\(alert.app.displayName): \(alert.compactSummary)")
        if isNavigating {
            updateLockScreenState(force: true)
        }
    }

    func sendTestNotification(app: DashboardNotificationApp) {
        let sample: DashboardNotificationAlert
        switch app {
        case .whatsapp:
            sample = DashboardNotificationAlert(
                app: .whatsapp,
                sender: "Prueba WhatsApp",
                message: "Mensaje de prueba en el tablero"
            )
        case .whatsappBusiness:
            sample = DashboardNotificationAlert(
                app: .whatsappBusiness,
                sender: "Prueba WA Business",
                message: "Cliente: ¿Ya vienes en camino?"
            )
        default:
            sample = DashboardNotificationAlert(
                app: app,
                sender: "Prueba",
                message: "Alerta de prueba"
            )
        }
        handleNotificationAlert(sample)
    }

    private func handleDashboardConnectionChange(connected: Bool, isSimulated: Bool) {
        if connected {
            if isSimulated {
                showToast("Simulador de tablero conectado")
            } else if bluetoothService.isHeroTIOConnected {
                showToast("Hero RideGuide detectado: iniciando enlace...")
            } else if bluetoothService.needsTXCharacteristicSelection {
                showToast("Conectado. Selecciona la característica TX en Moto.")
            } else {
                showToast("Tablero conectado")
            }

            if !isNavigating && settings.autoRecordFreeRideWhenConnected && !recorderService.isRecording {
                locationService.requestAlwaysAuthorization()
                locationService.setHighAccuracyBackgroundTracking(true)
                recorderService.start(
                    mode: .freeRide,
                    title: "Trayecto libre \(RideFormatters.dateTime(Date()))"
                )
            }
        } else {
            if !isNavigating && recorderService.isRecording && recorderService.currentMode == .freeRide {
                _ = finalizeActiveRecording(silent: false)
                locationService.setHighAccuracyBackgroundTracking(false)
            }
        }
    }

    private func handleLocationSample(_ sample: GeoPoint) {
        recorderService.appendSample(sample)

        guard let route = activeRoute, !route.instructions.isEmpty else {
            if bluetoothService.connectionState.isConnected {
                let speed = Int((sample.speedKmh ?? locationService.currentSpeedKmh).rounded())
                bluetoothService.send(
                    DashboardTurnPayload(
                        maneuver: .straight,
                        distanceToTurnMeters: 0,
                        remainingDistanceMeters: 0,
                        etaSeconds: 0,
                        roadName: recorderService.isRecording ? "Grabando trayecto" : "Conectado",
                        currentSpeedKmh: speed,
                        isNavigating: false,
                        notificationAlert: notificationBridge.activeAlert
                    )
                )
            }
            return
        }

        // Advance unvisited intermediate stops so rerouting only targets remaining stops.
        if nextWaypointIndex < route.waypoints.count - 1 {
            while nextWaypointIndex < route.waypoints.count - 1 &&
                    sample.distance(to: route.waypoints[nextWaypointIndex].point) < Self.waypointReachedRadiusMeters {
                nextWaypointIndex += 1
            }
        }

        let progress = NavigationProgressTracker.evaluate(
            sample: sample,
            route: route,
            cumulativePolylineDistances: cachedPolylineCumulativeDistances.isEmpty ? nil : cachedPolylineCumulativeDistances,
            currentStepIndex: currentStepIndex,
            lastMatchedSegmentIndex: lastMatchedSegmentIndex
        )
        currentStepIndex = progress.stepIndex
        lastMatchedSegmentIndex = progress.matchedSegmentIndex
        distanceToNextTurnMeters = progress.distanceToNextTurnMeters
        remainingDistanceMeters = progress.remainingDistanceMeters

        let upcomingStep = route.instructions[min(max(0, currentStepIndex), route.instructions.count - 1)]
        let distToNext = progress.distanceToNextTurnMeters
        let polylineLen = cachedPolylineCumulativeDistances.last ?? 0
        let baseDistance = polylineLen > 0 ? polylineLen : route.totalDistanceMeters
        let progressRatio = baseDistance > 0
            ? min(1.0, max(0.0, progress.remainingDistanceMeters / baseDistance))
            : 0
        remainingDurationSeconds = route.expectedDurationSeconds * progressRatio

        // Detect off-route deviation against the full planned polyline with adaptive GPS accuracy tolerance.
        let isNearDestination = (currentStepIndex == route.instructions.count - 1 && distToNext < 35)
        let accuracy = sample.horizontalAccuracyMeters ?? 15
        let hasUsableAccuracy = accuracy <= Self.maxAccuracyForRerouteMeters
        if !isNearDestination && hasUsableAccuracy && !route.polyline.isEmpty {
            let distFromPolyline = progress.distanceFromPolylineMeters
            distanceFromRouteMeters = distFromPolyline
            let offRouteThreshold = max(45.0, min(90.0, accuracy * 1.5 + 30.0))

            if distFromPolyline > offRouteThreshold {
                offRouteSampleCount += 1
                if offRouteStartedAt == nil {
                    offRouteStartedAt = Date()
                }
                let dwellElapsed = Date().timeIntervalSince(offRouteStartedAt ?? Date())
                let shouldConfirmOffRoute = (offRouteSampleCount >= Self.minOffRouteSamples && dwellElapsed >= Self.minOffRouteDwellSeconds)
                    || distFromPolyline > Self.immediateRerouteThresholdMeters

                if shouldConfirmOffRoute {
                    if !isOffRoute {
                        isOffRoute = true
                        voiceService.speak("Te desviaste de la ruta.")
                    }
                    if settings.autoRerouteEnabled && !isRecalculatingRoute {
                        let now = Date()
                        let cooldownElapsed = lastRerouteAttemptAt.map { now.timeIntervalSince($0) >= Self.rerouteCooldownSeconds } ?? true
                        if cooldownElapsed {
                            recalculateActiveRoute(from: sample, route: route)
                            return
                        }
                    }
                }
            } else if distFromPolyline <= Self.returnToRouteThresholdMeters {
                if isOffRoute && !isRecalculatingRoute {
                    showToast("Volviste a la ruta")
                }
                offRouteSampleCount = 0
                offRouteStartedAt = nil
                isOffRoute = false
                distanceFromRouteMeters = 0
            }
        }

        if !isRecalculatingRoute {
            pushDashboardFrame(instruction: upcomingStep, distanceToTurn: distToNext)
            if !isOffRoute {
                voiceService.announce(stepId: upcomingStep.id, instruction: upcomingStep.instruction, distanceMeters: distToNext)
            }
        }

        updateLockScreenState(force: false)

        if progress.hasArrived {
            stopNavigation(arrived: true)
        }
    }

    /// Recalculates the active route from the rider's current GPS position through all unvisited stops.
    private func recalculateActiveRoute(from sample: GeoPoint, route: PlannedRoute) {
        let remainingStops: [Waypoint]
        if route.waypoints.count >= 2 {
            let safeStart = min(max(1, nextWaypointIndex), route.waypoints.count - 1)
            remainingStops = Array(route.waypoints[safeStart...])
        } else if let last = route.waypoints.last {
            remainingStops = [last]
        } else {
            return
        }
        guard !remainingStops.isEmpty else { return }

        let origin = Waypoint(
            name: "Ubicación actual",
            subtitle: String(format: "%.4f, %.4f", sample.latitude, sample.longitude),
            point: sample
        )
        let newWaypoints = [origin] + remainingStops
        let originalId = route.id

        lastRerouteAttemptAt = Date()
        isOffRoute = true
        isRecalculatingRoute = true

        // Immediately show the reroute icon ("B") on the Hero Xpulse 200 dashboard and Lock Screen.
        let reroutePayload = DashboardTurnPayload(
            maneuver: .reroute,
            distanceToTurnMeters: 0,
            remainingDistanceMeters: Int(max(0, remainingDistanceMeters).rounded()),
            etaSeconds: Int(max(0, remainingDurationSeconds).rounded()),
            roadName: "Recalculando",
            currentSpeedKmh: Int(max(0, locationService.currentSpeedKmh).rounded()),
            isNavigating: true,
            roundaboutExit: 0,
            isGPSLost: false,
            arrivalDate: Date().addingTimeInterval(max(0, remainingDurationSeconds)),
            notificationAlert: notificationBridge.activeAlert
        )
        bluetoothService.send(reroutePayload)
        updateLockScreenState(force: true)
        voiceService.speak("Fuera de ruta. Recalculando.")
        showToast("Fuera de ruta. Recalculando...")

        rerouteTask?.cancel()
        rerouteTask = Task { [weak self] in
            guard let self else { return }
            do {
                var updatedRoute = try await self.routingService.calculateRoute(
                    name: route.name,
                    waypoints: newWaypoints
                )
                guard !Task.isCancelled, self.activeRoute?.id == originalId else { return }

                updatedRoute.id = originalId
                updatedRoute.notes = route.notes
                updatedRoute.isFavorite = route.isFavorite
                updatedRoute.createdAt = route.createdAt
                updatedRoute = updatedRoute.withNormalizedNavigationAnchors()
                let cumulative = GeoPoint.cumulativeDistances(of: updatedRoute.polyline)

                self.activeRoute = updatedRoute
                self.cachedPolylineCumulativeDistances = cumulative
                self.lastMatchedSegmentIndex = 0
                self.currentStepIndex = 0
                self.nextWaypointIndex = updatedRoute.waypoints.count > 1 ? 1 : 0
                self.offRouteSampleCount = 0
                self.offRouteStartedAt = nil
                self.isOffRoute = false
                self.isRecalculatingRoute = false
                self.distanceFromRouteMeters = 0

                let polylineLen = cumulative.last ?? 0
                let baseDistance = polylineLen > 0 ? polylineLen : updatedRoute.totalDistanceMeters
                if let firstStep = updatedRoute.instructions.first {
                    self.remainingDistanceMeters = baseDistance
                    self.remainingDurationSeconds = updatedRoute.expectedDurationSeconds
                    self.distanceToNextTurnMeters = firstStep.distanceAlongRouteMeters ?? firstStep.distanceMeters
                } else {
                    self.remainingDistanceMeters = baseDistance
                    self.remainingDurationSeconds = updatedRoute.expectedDurationSeconds
                    self.distanceToNextTurnMeters = 0
                }

                self.voiceService.reset()
                if let first = self.currentInstruction {
                    self.pushDashboardFrame(instruction: first, distanceToTurn: self.distanceToNextTurnMeters)
                    self.voiceService.speak("Ruta recalculada. \(first.instruction)")
                } else {
                    self.voiceService.speak("Ruta recalculada.")
                }
                self.updateLockScreenState(force: true)
                self.showToast("Ruta recalculada")
            } catch {
                guard !Task.isCancelled, self.activeRoute?.id == originalId else { return }
                self.isRecalculatingRoute = false
                self.offRouteSampleCount = 0
                self.updateLockScreenState(force: true)
                self.showToast("No se pudo recalcular la ruta")
            }
        }
    }

    private func pushDashboardFrame(instruction: TurnInstruction, distanceToTurn: Double) {
        let etaSec = max(0, remainingDurationSeconds)
        let activeManeuver = displayedManeuver
        let activeText = (activeManeuver == .straight || activeManeuver == .reroute)
            ? displayedInstructionText
            : instruction.instruction
        let payload = DashboardTurnPayload(
            maneuver: activeManeuver,
            distanceToTurnMeters: Int(max(0, isOffRoute ? distanceFromRouteMeters : distanceToTurn).rounded()),
            remainingDistanceMeters: Int(max(0, remainingDistanceMeters).rounded()),
            etaSeconds: Int(etaSec.rounded()),
            roadName: activeText,
            currentSpeedKmh: Int(max(0, locationService.currentSpeedKmh).rounded()),
            isNavigating: true,
            roundaboutExit: 0,
            isGPSLost: locationService.currentLocation == nil,
            arrivalDate: Date().addingTimeInterval(etaSec),
            notificationAlert: notificationBridge.activeAlert
        )
        bluetoothService.send(payload)
    }

    private func buildLockScreenState() -> NavigationActivityAttributes.ContentState {
        let activeAlert = notificationBridge.activeAlert
        let activeDist = isOffRoute ? distanceFromRouteMeters : distanceToNextTurnMeters
        return NavigationActivityAttributes.ContentState(
            maneuverSystemImage: displayedManeuver.systemImage,
            maneuverLabel: displayedManeuver.displayName,
            distanceToTurnText: RideFormatters.distance(meters: activeDist),
            instructionText: displayedInstructionText,
            nextTurnPreview: nextTurnPreviewText,
            remainingDistanceText: RideFormatters.distance(meters: remainingDistanceMeters),
            etaText: RideFormatters.duration(seconds: remainingDurationSeconds),
            speedText: RideFormatters.speed(kmh: locationService.currentSpeedKmh),
            isOffRoute: isOffRoute,
            isRerouting: isRecalculatingRoute,
            alertBadgeTitle: activeAlert?.app.displayName,
            alertBadgeMessage: activeAlert?.compactSummary
        )
    }

    private func updateLockScreenState(force: Bool) {
        lockScreenService.update(
            state: buildLockScreenState(),
            enabled: settings.showLockScreenNavigation,
            force: force
        )
    }

    @discardableResult
    private func finalizeActiveRecording(silent: Bool) -> RecordedTrip? {
        guard let trip = recorderService.finish(
            kmPerLiter: settings.fuelEfficiencyKmPerLiter,
            pricePerLiter: settings.fuelPricePerLiter
        ) else { return nil }

        recordedTrips.insert(trip, at: 0)
        persistTrips()
        if !silent {
            showToast("Viaje guardado (\(RideFormatters.distance(meters: trip.stats.distanceMeters)))")
        }
        return trip
    }

    // MARK: - Routes & Trips Library

    func saveRoute(_ route: PlannedRoute) {
        var updated = route
        updated.updatedAt = Date()
        updated.needsSync = true
        if let idx = savedRoutes.firstIndex(where: { $0.id == route.id }) {
            savedRoutes[idx] = updated
        } else {
            savedRoutes.insert(updated, at: 0)
        }
        persistRoutes()
        showToast("Ruta guardada en tu biblioteca")
    }

    func toggleFavorite(routeId: UUID) {
        guard let idx = savedRoutes.firstIndex(where: { $0.id == routeId }) else { return }
        savedRoutes[idx].isFavorite.toggle()
        savedRoutes[idx].updatedAt = Date()
        savedRoutes[idx].needsSync = true
        persistRoutes()
    }

    func deleteRoute(id: UUID) {
        savedRoutes.removeAll { $0.id == id }
        persistRoutes()
    }

    func deleteTrip(id: UUID) {
        recordedTrips.removeAll { $0.id == id }
        persistTrips()
    }

    func updateSettings(_ newSettings: RiderSettings) {
        settings = newSettings
        voiceService.isEnabled = newSettings.voiceGuidanceEnabled
        bluetoothService.updateProtocolConfig(newSettings.bleConfig)
        persistSettings()
    }

    // MARK: - Account & Sync

    func signIn(email: String, password: String) async throws {
        let newSession = try await authService.signIn(email: email, password: password)
        session = newSession
        try store.saveSession(newSession)
        showToast("Sesión iniciada como \(newSession.user.displayName)")
        await syncNow()
    }

    func signUp(email: String, password: String, displayName: String) async throws {
        let newSession = try await authService.signUp(email: email, password: password, displayName: displayName)
        session = newSession
        try store.saveSession(newSession)
        showToast("Cuenta creada correctamente")
        await syncNow()
    }

    func handleAppleSignIn(credential: ASAuthorizationAppleIDCredential) async throws {
        let newSession = try await authService.signInWithApple(credential: credential)
        session = newSession
        try store.saveSession(newSession)
        showToast("Bienvenido, \(newSession.user.displayName)")
        await syncNow()
    }

    func signOut() async {
        await authService.signOut(accessToken: session?.accessToken)
        session = nil
        try? store.saveSession(nil)
        syncStatus = .localOnly
        showToast("Sesión cerrada")
    }

    func syncNow() async {
        guard let session else {
            syncStatus = .localOnly
            return
        }
        guard AppConfig.isCloudConfigured else {
            syncStatus = .localOnly
            return
        }

        syncStatus = .syncing
        do {
            let result = try await syncService.syncLibrary(
                authSession: session,
                localRoutes: savedRoutes,
                localTrips: recordedTrips
            )
            savedRoutes = result.routes.sorted { $0.updatedAt > $1.updatedAt }
            recordedTrips = result.trips.sorted { $0.startedAt > $1.startedAt }
            persistRoutes()
            persistTrips()
            syncStatus = .synced(Date())
        } catch {
            syncStatus = .error(error.localizedDescription)
        }
    }

    // MARK: - Persistence & Toast Helpers

    private func persistRoutes() {
        do {
            try store.saveRoutes(savedRoutes)
        } catch {
            alert = AppAlert(title: "Error de almacenamiento", message: "No se pudieron guardar las rutas: \(error.localizedDescription)")
        }
    }

    private func persistTrips() {
        do {
            try store.saveTrips(recordedTrips)
        } catch {
            alert = AppAlert(title: "Error de almacenamiento", message: "No se pudieron guardar los viajes: \(error.localizedDescription)")
        }
    }

    private func persistSettings() {
        do {
            try store.saveSettings(settings)
        } catch {
            alert = AppAlert(title: "Error de almacenamiento", message: "No se pudieron guardar los ajustes: \(error.localizedDescription)")
        }
    }

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
