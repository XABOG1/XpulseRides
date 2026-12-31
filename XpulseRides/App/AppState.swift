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
    let authService = AuthService()
    let syncService = CloudSyncService()

    private var cancellables = Set<AnyCancellable>()
    private var toastDismissTask: Task<Void, Never>?
    private var rerouteTask: Task<Void, Never>?
    private var offRouteSampleCount: Int = 0
    private var nextWaypointIndex: Int = 1
    private var lastRerouteAttemptAt: Date?
    private var hasAppeared = false

    private static let offRouteThresholdMeters: Double = 55
    private static let immediateRerouteThresholdMeters: Double = 100
    private static let maxAccuracyForRerouteMeters: Double = 50
    private static let minOffRouteSamples: Int = 2
    private static let rerouteCooldownSeconds: TimeInterval = 8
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

    /// Instruction currently displayed to the rider (the upcoming turn when approaching it).
    var currentInstruction: TurnInstruction? {
        guard let route = activeRoute, !route.instructions.isEmpty else { return nil }
        let displayIndex: Int
        if currentStepIndex + 1 < route.instructions.count {
            displayIndex = currentStepIndex + 1
        } else {
            displayIndex = min(max(0, currentStepIndex), route.instructions.count - 1)
        }
        return route.instructions[displayIndex]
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

        rerouteTask?.cancel()
        rerouteTask = nil
        offRouteSampleCount = 0
        lastRerouteAttemptAt = nil
        isOffRoute = false
        isRecalculatingRoute = false
        nextWaypointIndex = route.waypoints.count > 1 ? 1 : 0

        activeRoute = route
        draftPreviewRoute = nil
        currentStepIndex = 0
        remainingDistanceMeters = route.totalDistanceMeters
        remainingDurationSeconds = route.expectedDurationSeconds
        distanceToNextTurnMeters = route.instructions.first?.distanceMeters ?? 0

        voiceService.reset()
        voiceService.isEnabled = settings.voiceGuidanceEnabled
        locationService.requestAlwaysAuthorization()
        locationService.setHighAccuracyBackgroundTracking(true)
        recorderService.start(mode: .guided, title: route.name, routeId: route.id)

        if let first = currentInstruction {
            pushDashboardFrame(instruction: first, distanceToTurn: distanceToNextTurnMeters)
            voiceService.announce(stepId: first.id, instruction: first.instruction, distanceMeters: distanceToNextTurnMeters)
        }

        selectedTab = .map
        showToast("Navegación iniciada: \(route.name)")
        return true
    }

    func stopNavigation(arrived: Bool = false) {
        guard activeRoute != nil else { return }
        rerouteTask?.cancel()
        rerouteTask = nil
        offRouteSampleCount = 0
        lastRerouteAttemptAt = nil
        isOffRoute = false
        isRecalculatingRoute = false
        nextWaypointIndex = 1

        let savedTrip = finalizeActiveRecording(silent: true)
        activeRoute = nil
        currentStepIndex = 0
        distanceToNextTurnMeters = 0
        remainingDistanceMeters = 0
        remainingDurationSeconds = 0
        voiceService.reset()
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

    func toggleVoiceGuidance() {
        settings.voiceGuidanceEnabled.toggle()
        voiceService.isEnabled = settings.voiceGuidanceEnabled
        if !settings.voiceGuidanceEnabled {
            voiceService.reset()
        }
        persistSettings()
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
                        isNavigating: false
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

        // Look ahead up to 3 steps so navigation recovers cleanly if a rider bypasses a turn.
        let maxLookAhead = min(route.instructions.count - 1, currentStepIndex + 3)
        if currentStepIndex < maxLookAhead {
            for candidateIndex in stride(from: maxLookAhead, through: currentStepIndex + 1, by: -1) {
                let candidate = route.instructions[candidateIndex]
                if sample.distance(to: candidate.anchorPoint) < 40 {
                    currentStepIndex = candidateIndex
                    break
                }
            }
        }

        let nextIndex = min(currentStepIndex + 1, route.instructions.count - 1)
        let upcomingStep = route.instructions[nextIndex]
        let distToNext = sample.distance(to: upcomingStep.anchorPoint)

        // Detect off-route deviation against the full planned polyline (ignore inaccurate cell/Wi-Fi fixes).
        let isNearDestination = (nextIndex == route.instructions.count - 1 && distToNext < 35)
        let hasUsableAccuracy = (sample.horizontalAccuracyMeters ?? 0) <= Self.maxAccuracyForRerouteMeters
        if !isNearDestination && hasUsableAccuracy && !route.polyline.isEmpty {
            let distFromPolyline = GeoPoint.minimumDistance(from: sample, toPolyline: route.polyline)
            if distFromPolyline > Self.offRouteThresholdMeters {
                offRouteSampleCount += 1
                isOffRoute = true
                let shouldRerouteImmediately = distFromPolyline > Self.immediateRerouteThresholdMeters
                if !isRecalculatingRoute && (offRouteSampleCount >= Self.minOffRouteSamples || shouldRerouteImmediately) {
                    let now = Date()
                    let cooldownElapsed = lastRerouteAttemptAt.map { now.timeIntervalSince($0) >= Self.rerouteCooldownSeconds } ?? true
                    if cooldownElapsed {
                        recalculateActiveRoute(from: sample, route: route)
                        return
                    }
                }
            } else {
                offRouteSampleCount = 0
                isOffRoute = false
            }
        }

        distanceToNextTurnMeters = distToNext

        var remDist = distToNext
        if nextIndex < route.instructions.count {
            for idx in nextIndex..<route.instructions.count {
                remDist += route.instructions[idx].distanceMeters
            }
        }
        remainingDistanceMeters = remDist

        let progressRatio = route.totalDistanceMeters > 0
            ? min(1.0, max(0.0, remDist / route.totalDistanceMeters))
            : 0
        remainingDurationSeconds = route.expectedDurationSeconds * progressRatio

        if !isRecalculatingRoute {
            pushDashboardFrame(instruction: upcomingStep, distanceToTurn: distToNext)
            voiceService.announce(stepId: upcomingStep.id, instruction: upcomingStep.instruction, distanceMeters: distToNext)
        }

        if nextIndex == route.instructions.count - 1 && distToNext < 25 {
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
        isRecalculatingRoute = true

        // Immediately show the reroute icon ("B") on the Hero Xpulse 200 dashboard.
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
            arrivalDate: Date().addingTimeInterval(max(0, remainingDurationSeconds))
        )
        bluetoothService.send(reroutePayload)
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

                self.activeRoute = updatedRoute
                self.currentStepIndex = 0
                self.nextWaypointIndex = updatedRoute.waypoints.count > 1 ? 1 : 0
                self.offRouteSampleCount = 0
                self.isOffRoute = false
                self.isRecalculatingRoute = false
                self.remainingDistanceMeters = updatedRoute.totalDistanceMeters
                self.remainingDurationSeconds = updatedRoute.expectedDurationSeconds
                self.distanceToNextTurnMeters = updatedRoute.instructions.first?.distanceMeters ?? 0

                self.voiceService.reset()
                if let first = self.currentInstruction {
                    self.pushDashboardFrame(instruction: first, distanceToTurn: self.distanceToNextTurnMeters)
                    self.voiceService.speak("Ruta recalculada. \(first.instruction)")
                } else {
                    self.voiceService.speak("Ruta recalculada.")
                }
                self.showToast("Ruta recalculada")
            } catch {
                guard !Task.isCancelled, self.activeRoute?.id == originalId else { return }
                self.isRecalculatingRoute = false
                self.offRouteSampleCount = 0
                self.showToast("No se pudo recalcular la ruta")
            }
        }
    }

    private func pushDashboardFrame(instruction: TurnInstruction, distanceToTurn: Double) {
        let etaSec = max(0, remainingDurationSeconds)
        let payload = DashboardTurnPayload(
            maneuver: instruction.maneuver,
            distanceToTurnMeters: Int(max(0, distanceToTurn).rounded()),
            remainingDistanceMeters: Int(max(0, remainingDistanceMeters).rounded()),
            etaSeconds: Int(etaSec.rounded()),
            roadName: instruction.instruction,
            currentSpeedKmh: Int(max(0, locationService.currentSpeedKmh).rounded()),
            isNavigating: true,
            roundaboutExit: 0,
            isGPSLost: locationService.currentLocation == nil,
            arrivalDate: Date().addingTimeInterval(etaSec)
        )
        bluetoothService.send(payload)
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
