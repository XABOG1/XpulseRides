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
    @Published var draftPreviewRoute: PlannedRoute?

    // UI feedback
    @Published var toastMessage: String?
    @Published var alertMessage: String?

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
        locationService.requestWhenInUseAuthorization()
        locationService.startUpdating()
    }

    // MARK: - Navigation & Free Ride

    var isNavigating: Bool {
        activeRoute != nil
    }

    var currentInstruction: TurnInstruction? {
        guard let route = activeRoute, !route.instructions.isEmpty else { return nil }
        let safeIndex = min(max(0, currentStepIndex), route.instructions.count - 1)
        return route.instructions[safeIndex]
    }

    @discardableResult
    func startNavigation(route: PlannedRoute) -> Bool {
        if settings.requireDashboardToStartRoute && !bluetoothService.connectionState.isConnected {
            alertMessage = "Para iniciar una ruta necesitas conectar el tablero de tu moto (o activar el modo Simulador en la pestaña Moto)."
            return false
        }

        // If a free-ride auto-recording is running, finalize it before switching to guided navigation.
        if recorderService.isRecording && recorderService.currentMode == .freeRide {
            finalizeActiveRecording(silent: true)
        }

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

        if let first = route.instructions.first {
            pushDashboardFrame(instruction: first, distanceToTurn: distanceToNextTurnMeters)
            voiceService.announce(stepId: first.id, instruction: first.instruction, distanceMeters: distanceToNextTurnMeters)
        }

        selectedTab = .map
        showToast("Navegación iniciada: \(route.name)")
        return true
    }

    func stopNavigation() {
        guard activeRoute != nil else { return }
        finalizeActiveRecording(silent: false)
        activeRoute = nil
        currentStepIndex = 0
        distanceToNextTurnMeters = 0
        remainingDistanceMeters = 0
        remainingDurationSeconds = 0
        voiceService.reset()
        bluetoothService.send(.idle)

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
            showToast(isSimulated ? "Simulador de tablero conectado" : "Tablero conectado")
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
                finalizeActiveRecording(silent: false)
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

        // Advance step when rider gets close to the next anchor point
        if currentStepIndex < route.instructions.count - 1 {
            let nextStep = route.instructions[currentStepIndex + 1]
            if sample.distance(to: nextStep.anchorPoint) < 40 {
                currentStepIndex += 1
            }
        }

        let currentStep = route.instructions[currentStepIndex]
        let distToNext: Double
        if currentStepIndex < route.instructions.count - 1 {
            distToNext = sample.distance(to: route.instructions[currentStepIndex + 1].anchorPoint)
        } else {
            distToNext = sample.distance(to: currentStep.anchorPoint)
        }

        distanceToNextTurnMeters = distToNext

        var remDist = distToNext
        if currentStepIndex + 1 < route.instructions.count {
            for idx in (currentStepIndex + 1)..<route.instructions.count {
                remDist += route.instructions[idx].distanceMeters
            }
        }
        remainingDistanceMeters = remDist

        let progressRatio = route.totalDistanceMeters > 0
            ? min(1.0, max(0.0, remDist / route.totalDistanceMeters))
            : 0
        remainingDurationSeconds = route.expectedDurationSeconds * progressRatio

        pushDashboardFrame(instruction: currentStep, distanceToTurn: distToNext)
        voiceService.announce(stepId: currentStep.id, instruction: currentStep.instruction, distanceMeters: distToNext)

        if currentStepIndex == route.instructions.count - 1 && distToNext < 25 {
            showToast("¡Llegaste a tu destino!")
            stopNavigation()
        }
    }

    private func pushDashboardFrame(instruction: TurnInstruction, distanceToTurn: Double) {
        let payload = DashboardTurnPayload(
            maneuver: instruction.maneuver,
            distanceToTurnMeters: Int(max(0, distanceToTurn).rounded()),
            remainingDistanceMeters: Int(max(0, remainingDistanceMeters).rounded()),
            etaSeconds: Int(max(0, remainingDurationSeconds).rounded()),
            roadName: instruction.instruction,
            currentSpeedKmh: Int(max(0, locationService.currentSpeedKmh).rounded()),
            isNavigating: true
        )
        bluetoothService.send(payload)
    }

    private func finalizeActiveRecording(silent: Bool) {
        guard let trip = recorderService.finish(
            kmPerLiter: settings.fuelEfficiencyKmPerLiter,
            pricePerLiter: settings.fuelPricePerLiter
        ) else { return }

        recordedTrips.insert(trip, at: 0)
        persistTrips()
        if !silent {
            showToast("Viaje guardado (\(RideFormatters.distance(meters: trip.stats.distanceMeters)))")
        }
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
            alertMessage = "No se pudieron guardar las rutas: \(error.localizedDescription)"
        }
    }

    private func persistTrips() {
        do {
            try store.saveTrips(recordedTrips)
        } catch {
            alertMessage = "No se pudieron guardar los viajes: \(error.localizedDescription)"
        }
    }

    private func persistSettings() {
        do {
            try store.saveSettings(settings)
        } catch {
            alertMessage = "No se pudieron guardar los ajustes: \(error.localizedDescription)"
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
