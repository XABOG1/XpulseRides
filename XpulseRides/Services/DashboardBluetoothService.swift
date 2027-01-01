import Combine
import CoreBluetooth
import Foundation
import UIKit

/// Known Hero RideGuide Telit Terminal I/O (TIO) GATT layouts.
struct HeroTIOProfile: Equatable {
    let displayName: String
    let serviceUUID: CBUUID
    let dataRxUUID: CBUUID      // phone writes frames here (Data RX)
    let dataTxUUID: CBUUID      // cluster notifies here (Data TX)
    let creditsRxUUID: CBUUID   // phone writes uint8 credits here (Credits RX)
    let creditsTxUUID: CBUUID   // cluster indicates uint8 credits here (Credits TX)

    /// Standard Telit Terminal I/O (`0xFEFB`) used by Xpulse 200 / 200 4V LCD clusters (e.g. `HERO_ E327`).
    static let telitFEFB = HeroTIOProfile(
        displayName: "Hero RideGuide (Telit FEFB)",
        serviceUUID: CBUUID(string: "0000FEFB-0000-1000-8000-00805F9B34FB"),
        dataRxUUID: CBUUID(string: "00000001-0000-1000-8000-008025000000"),
        dataTxUUID: CBUUID(string: "00000002-0000-1000-8000-008025000000"),
        creditsRxUUID: CBUUID(string: "00000003-0000-1000-8000-008025000000"),
        creditsTxUUID: CBUUID(string: "00000004-0000-1000-8000-008025000000")
    )

    /// Alternate Hero RideGuide TIO layout used by newer TFT/LCD consoles (Xpulse 210, Xtreme 125R).
    static let heroE837 = HeroTIOProfile(
        displayName: "Hero RideGuide (E837D9A2)",
        serviceUUID: CBUUID(string: "E837D9A2-9C49-4493-9547-8E6918A59CA8"),
        dataRxUUID: CBUUID(string: "64AECB40-849A-44F1-934F-ADDC4B316423"),
        dataTxUUID: CBUUID(string: "B792A4BB-DB87-436A-9066-DB63C5FB3F00"),
        creditsRxUUID: CBUUID(string: "F535DD6E-7975-4ABD-9719-491E38A81179"),
        creditsTxUUID: CBUUID(string: "36E8614B-2DED-45C1-9AD3-C9F59A01F21E")
    )

    static let all: [HeroTIOProfile] = [.telitFEFB, .heroE837]
}

/// CoreBluetooth central manager for Hero Xpulse 200 / 210 (RideGuide Telit TIO `FEFB` & `E837D9A2`)
/// and custom generic XR v1 BLE receivers, with automatic TIO handshake, credit-based flow control,
/// 800 ms navigation repeat loop, phone status keepalive, MTU-safe chunking, and Simulator mode.
@MainActor
final class DashboardBluetoothService: NSObject, ObservableObject {
    /// Standard Apple Notification Center Service UUID exposed by BLE peripherals supporting iOS notifications.
    static let ancsServiceUUID = "7905F431-B5CE-4E99-A40F-4B1E122D00D2"

    @Published private(set) var connectionState: DashboardConnectionState = .idle
    @Published private(set) var discoveredDevices: [DiscoveredDashboard] = []
    @Published private(set) var discoveredCharacteristics: [DiscoveredGATTCharacteristic] = []
    @Published private(set) var lastPayload: DashboardTurnPayload = .idle
    @Published private(set) var lastNotificationAlert: DashboardNotificationAlert?
    @Published private(set) var lastEncodedFrameHex: String = ""
    @Published private(set) var lastEncodedFrameASCII: String = ""
    @Published private(set) var lastNotificationFrameHex: String = ""
    @Published private(set) var lastReceivedFrameHex: String = ""
    @Published private(set) var lastConsoleEvent: String = ""
    @Published private(set) var activeTxCharacteristicUUID: String?
    @Published private(set) var activeNotifyCharacteristicUUID: String?
    @Published private(set) var activeCreditsRxCharacteristicUUID: String?
    @Published private(set) var activeCreditsTxCharacteristicUUID: String?
    @Published private(set) var activeHeroProfileName: String?
    @Published private(set) var heroHandshakeState: HeroTIOHandshakeState = .inactive
    @Published private(set) var dashboardSupportsANCS: Bool = false
    @Published private(set) var protocolConfig: BLEProtocolConfig

    /// Callback signature: (isConnected, isSimulated)
    var onConnectionChanged: ((Bool, Bool) -> Void)?
    /// Fired when the rider pairs with a real peripheral or assigns GATT UUIDs so AppState persists settings.
    var onProtocolConfigUpdated: ((BLEProtocolConfig) -> Void)?

    private var centralManager: CBCentralManager?
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var characteristicsByKey: [String: CBCharacteristic] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var txCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var creditsRxCharacteristic: CBCharacteristic?
    private var creditsTxCharacteristic: CBCharacteristic?
    private var activeHeroProfile: HeroTIOProfile?
    private var isSimulating = false
    private var pendingScan = false
    private var pendingReconnectId: UUID?
    private var pendingCharacteristicDiscoveries = 0
    private var scanTimeoutTask: Task<Void, Never>?
    private var handshakeFallbackTask: Task<Void, Never>?
    private var initialStatusRetryTask: Task<Void, Never>?
    private var repeatNavTask: Task<Void, Never>?
    private var keepaliveTask: Task<Void, Never>?
    private var clearFollowupTask: Task<Void, Never>?
    private var creditRetryCount = 0
    private var pendingCreditsToGrant = 0
    private var isCreditWriteInFlight = false
    private var lastFrameSentAt: Date = .distantPast
    private var isUsingHeroTIO: Bool { activeHeroProfile != nil }

    private static let initialCreditsGrant: UInt8 = 10
    private static let navRepeatIntervalNs: UInt64 = 800_000_000      // 800 ms (official Hero RideGuide cadence)
    private static let keepaliveIntervalNs: UInt64 = 3_000_000_000    // 3 s phone status when idle
    private static let handshakeFallbackNs: UInt64 = 3_500_000_000    // 3.5 s fallback if cluster omits 0x35 ACK

    init(protocolConfig: BLEProtocolConfig = .xpulse200Default) {
        self.protocolConfig = protocolConfig
        super.init()
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    var needsTXCharacteristicSelection: Bool {
        guard case .connected(_, let simulated) = connectionState, !simulated else { return false }
        return txCharacteristic == nil
    }

    var isHeroTIOConnected: Bool {
        guard case .connected(_, let simulated) = connectionState, !simulated else { return false }
        return activeHeroProfile != nil
    }

    private func makeHeroEncoder() -> HeroRideGuideEncoder {
        HeroRideGuideEncoder(
            frameMode: protocolConfig.heroFrameMode,
            useNearTurnLowercase: protocolConfig.heroUseNearTurnLowercase,
            riderName: protocolConfig.heroRiderName
        )
    }

    private func currentEncoder() -> any DashboardFrameEncoder {
        switch protocolConfig.protocolKind {
        case .heroRideGuide:
            return makeHeroEncoder()
        case .genericXR:
            return TemplateDashboardEncoder()
        }
    }

    private func currentBatteryPercent() -> Int {
        let level = UIDevice.current.batteryLevel
        if level < 0 {
            return 80 // Simulator / unknown battery — avoid showing false "Low Batt"
        }
        return Int((level * 100.0).rounded())
    }

    func updateProtocolConfig(_ config: BLEProtocolConfig) {
        self.protocolConfig = config
        if let peripheral = connectedPeripheral, !isSimulating {
            if config.protocolKind == .heroRideGuide {
                if activeHeroProfile == nil {
                    if !detectAndStartHeroTIOIfAvailable(on: peripheral) {
                        applyConfiguredCharacteristics(on: peripheral)
                    }
                }
            } else {
                cancelTimers()
                activeHeroProfile = nil
                activeHeroProfileName = nil
                heroHandshakeState = .inactive
                applyConfiguredCharacteristics(on: peripheral)
            }
        }
        refreshPreviewEncoding(for: lastPayload)
    }

    func updateHeroFrameMode(_ mode: HeroNavigationFrameMode) {
        var updated = protocolConfig
        updated.heroFrameMode = mode
        updated.protocolKind = .heroRideGuide
        protocolConfig = updated
        onProtocolConfigUpdated?(updated)
        refreshPreviewEncoding(for: lastPayload)

        if isHeroTIOConnected && heroHandshakeState.isReady && lastPayload.isNavigating {
            sendEncodedFrame(makeHeroEncoder().navigationFrame(lastPayload))
        }
    }

    func updateHeroNearTurnLowercase(_ enabled: Bool) {
        var updated = protocolConfig
        updated.heroUseNearTurnLowercase = enabled
        protocolConfig = updated
        onProtocolConfigUpdated?(updated)
        refreshPreviewEncoding(for: lastPayload)
    }

    func retryHeroHandshake() {
        guard let peripheral = connectedPeripheral, !isSimulating, activeHeroProfile != nil else { return }
        creditRetryCount = 0
        startHeroTIOHandshake(on: peripheral)
    }

    /// Sends a synthetic turn instruction immediately so the rider can verify the cluster display while parked.
    func sendTestTurn(_ maneuver: ManeuverType) {
        let payload = DashboardTurnPayload(
            maneuver: maneuver,
            distanceToTurnMeters: maneuver == .arrive || maneuver == .reroute ? 0 : 250,
            remainingDistanceMeters: maneuver == .arrive ? 0 : 1_500,
            etaSeconds: maneuver == .arrive ? 0 : 300,
            roadName: maneuver == .arrive ? "Destino prueba" : "Calle 10 Prueba",
            currentSpeedKmh: 0,
            isNavigating: true,
            roundaboutExit: (maneuver == .roundabout || maneuver == .roundaboutLeft || maneuver == .roundaboutRight) ? 2 : 0,
            isGPSLost: false,
            arrivalDate: Date().addingTimeInterval(300)
        )
        send(payload)
    }

    /// Immediately transmits the opcode `3` phone status frame (`\n3<batt><net><name>\n`) to exit "Waiting Bluetooth".
    func sendPhoneStatusNow() {
        let frame = makeHeroEncoder().phoneStatusFrame(batteryPercent: currentBatteryPercent(), networkLevel: 2)
        sendEncodedFrame(frame)
    }

    /// Encodes and forwards a WhatsApp / WhatsApp Business / call alert packet ("XN" v1) for custom BLE HUD receivers
    /// and stores it for preview inside the Moto tab and active navigation overlay.
    func sendNotificationAlert(_ alert: DashboardNotificationAlert) {
        lastNotificationAlert = alert
        let frame = TemplateDashboardEncoder().encodeNotificationAlert(alert)
        lastNotificationFrameHex = frame.map { String(format: "%02X", $0) }.joined(separator: " ")
        guard connectionState.isConnected, !isSimulating, !isUsingHeroTIO else { return }
        sendRawFrameToPeripheral(frame)
    }

    func clearNotificationAlert() {
        lastNotificationAlert = nil
    }

    private func ensureCentralManager() -> CBCentralManager {
        if let existing = centralManager {
            return existing
        }
        let manager = CBCentralManager(
            delegate: self,
            queue: .main,
            options: [
                CBCentralManagerOptionShowPowerAlertKey: true,
                CBCentralManagerOptionRestoreIdentifierKey: AppConfig.bleRestoreIdentifier
            ]
        )
        centralManager = manager
        return manager
    }

    func startScan() {
        if isSimulating {
            disconnect()
        }
        discoveredDevices.removeAll()
        peripheralsById.removeAll()

        let manager = ensureCentralManager()
        if manager.state == .unknown || manager.state == .resetting {
            pendingScan = true
            connectionState = .bluetoothUnavailable("Inicializando Bluetooth...")
            return
        }
        guard manager.state == .poweredOn else {
            pendingScan = false
            connectionState = .bluetoothUnavailable(stateDescription(manager.state))
            return
        }

        beginScan(with: manager)
    }

    private func beginScan(with manager: CBCentralManager) {
        pendingScan = false
        connectionState = .scanning

        loadAlreadyPairedPeripherals(using: manager)

        let services: [CBUUID]?
        if protocolConfig.requireServiceFilterDuringScan,
           let serviceUUID = CBUUID(safeString: protocolConfig.serviceUUID) {
            services = [serviceUUID]
        } else {
            services = nil
        }

        manager.scanForPeripherals(
            withServices: services,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )

        scanTimeoutTask?.cancel()
        scanTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stopScan()
        }
    }

    private func loadAlreadyPairedPeripherals(using manager: CBCentralManager) {
        var retrieved: [CBPeripheral] = []

        if let lastIdString = protocolConfig.lastDeviceId, let lastUUID = UUID(uuidString: lastIdString) {
            retrieved.append(contentsOf: manager.retrievePeripherals(withIdentifiers: [lastUUID]))
        }

        var serviceUUIDs: [CBUUID] = HeroTIOProfile.all.map(\.serviceUUID)
        if let custom = CBUUID(safeString: protocolConfig.serviceUUID), !serviceUUIDs.contains(custom) {
            serviceUUIDs.append(custom)
        }
        retrieved.append(contentsOf: manager.retrieveConnectedPeripherals(withServices: serviceUUIDs))

        for peripheral in retrieved {
            peripheralsById[peripheral.identifier] = peripheral
            let fallbackName = (peripheral.identifier.uuidString == protocolConfig.lastDeviceId ? protocolConfig.lastDeviceName : nil) ?? "Dispositivo vinculado"
            let device = DiscoveredDashboard(
                id: peripheral.identifier,
                name: peripheral.name ?? fallbackName,
                rssi: 0,
                advertisedServiceUUIDs: [],
                isAlreadyPaired: true
            )
            upsertDiscovered(device)
        }
    }

    func reconnectLastDevice() {
        guard let idString = protocolConfig.lastDeviceId,
              let uuid = UUID(uuidString: idString) else {
            startScan()
            return
        }
        if isSimulating {
            disconnect()
        }
        let manager = ensureCentralManager()
        guard manager.state == .poweredOn else {
            pendingReconnectId = uuid
            connectionState = .bluetoothUnavailable("Inicializando Bluetooth...")
            return
        }
        performReconnect(uuid: uuid, using: manager)
    }

    private func performReconnect(uuid: UUID, using manager: CBCentralManager) {
        pendingReconnectId = nil
        let peripherals = manager.retrievePeripherals(withIdentifiers: [uuid])
        guard let target = peripherals.first else {
            startScan()
            return
        }
        stopScan()
        peripheralsById[target.identifier] = target
        connectedPeripheral = target
        target.delegate = self
        let displayName = target.name ?? protocolConfig.lastDeviceName ?? "Xpulse 200"
        connectionState = .connecting(displayName)
        manager.connect(target, options: nil)
    }

    func stopScan() {
        pendingScan = false
        scanTimeoutTask?.cancel()
        scanTimeoutTask = nil
        centralManager?.stopScan()
        if case .scanning = connectionState {
            connectionState = .idle
        }
    }

    func connect(to device: DiscoveredDashboard) {
        stopScan()
        guard let peripheral = peripheralsById[device.id] else {
            connectionState = .disconnected(reason: "El dispositivo ya no está disponible")
            return
        }
        resetGATTState()
        connectedPeripheral = peripheral
        peripheral.delegate = self
        connectionState = .connecting(device.name)
        ensureCentralManager().connect(peripheral, options: nil)
    }

    func connectSimulator() {
        stopScan()
        let previous = connectedPeripheral
        connectedPeripheral = nil
        resetGATTState()
        if let previous {
            centralManager?.cancelPeripheralConnection(previous)
        }
        isSimulating = true
        connectionState = .connected(deviceName: "Tablero Simulado", isSimulated: true)
        refreshPreviewEncoding(for: lastPayload)
        onConnectionChanged?(true, true)
    }

    func disconnect() {
        stopScan()
        pendingReconnectId = nil
        if isSimulating {
            isSimulating = false
            lastPayload = .idle
            connectionState = .idle
            onConnectionChanged?(false, true)
            return
        }
        let previous = connectedPeripheral
        connectedPeripheral = nil
        resetGATTState()
        if let previous {
            centralManager?.cancelPeripheralConnection(previous)
        }
        lastPayload = .idle
        connectionState = .idle
        onConnectionChanged?(false, false)
    }

    /// Manually assigns a discovered GATT characteristic as the TX write channel and saves it.
    func selectTxCharacteristic(_ item: DiscoveredGATTCharacteristic) {
        guard let characteristic = characteristicsByKey[item.id] else { return }
        txCharacteristic = characteristic
        activeTxCharacteristicUUID = item.characteristicUUID

        var updated = protocolConfig
        updated.serviceUUID = item.serviceUUID
        updated.txCharacteristicUUID = item.characteristicUUID
        protocolConfig = updated
        onProtocolConfigUpdated?(updated)
    }

    /// Manually assigns a discovered GATT characteristic as the Notify/Indicate channel and saves it.
    func selectNotifyCharacteristic(_ item: DiscoveredGATTCharacteristic) {
        guard let peripheral = connectedPeripheral,
              let characteristic = characteristicsByKey[item.id] else { return }
        if let old = notifyCharacteristic {
            peripheral.setNotifyValue(false, for: old)
        }
        notifyCharacteristic = characteristic
        activeNotifyCharacteristicUUID = item.characteristicUUID
        if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
            peripheral.setNotifyValue(true, for: characteristic)
        }

        var updated = protocolConfig
        if updated.serviceUUID.isEmpty {
            updated.serviceUUID = item.serviceUUID
        }
        updated.notifyCharacteristicUUID = item.characteristicUUID
        protocolConfig = updated
        onProtocolConfigUpdated?(updated)
    }

    func send(_ payload: DashboardTurnPayload) {
        let wasNavigating = lastPayload.isNavigating
        lastPayload = payload

        if protocolConfig.protocolKind == .heroRideGuide && isUsingHeroTIO {
            clearFollowupTask?.cancel()
            clearFollowupTask = nil

            let heroEncoder = makeHeroEncoder()
            if payload.isNavigating {
                let frame = heroEncoder.navigationFrame(payload)
                updateEncodedPreview(frame)
                if heroHandshakeState.isReady {
                    sendRawFrameToPeripheral(frame)
                    ensureNavRepeatTimerRunning()
                }
            } else {
                stopNavRepeatTimer()
                if wasNavigating && heroHandshakeState.isReady {
                    // Hero clusters keep the last arrow until replaced by "cancelled" + phone status.
                    let cancelFrame = heroEncoder.cancelledFrame()
                    sendEncodedFrame(cancelFrame)
                    clearFollowupTask = Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        guard !Task.isCancelled, let self, !self.lastPayload.isNavigating else { return }
                        self.sendPhoneStatusNow()
                    }
                } else {
                    let statusFrame = heroEncoder.phoneStatusFrame(batteryPercent: currentBatteryPercent(), networkLevel: 2)
                    updateEncodedPreview(statusFrame)
                    if heroHandshakeState.isReady && Date().timeIntervalSince(lastFrameSentAt) >= 2.5 {
                        sendRawFrameToPeripheral(statusFrame)
                    }
                }
            }
            return
        }

        let frame = currentEncoder().encode(payload)
        updateEncodedPreview(frame)
        guard connectionState.isConnected, !isSimulating else { return }
        sendRawFrameToPeripheral(frame)
    }

    private func sendEncodedFrame(_ frame: Data) {
        updateEncodedPreview(frame)
        guard connectionState.isConnected, !isSimulating else { return }
        sendRawFrameToPeripheral(frame)
    }

    private func refreshPreviewEncoding(for payload: DashboardTurnPayload) {
        let frame: Data
        if protocolConfig.protocolKind == .heroRideGuide {
            let hero = makeHeroEncoder()
            frame = payload.isNavigating
                ? hero.navigationFrame(payload)
                : hero.phoneStatusFrame(batteryPercent: currentBatteryPercent(), networkLevel: 2)
        } else {
            frame = TemplateDashboardEncoder().encode(payload)
        }
        updateEncodedPreview(frame)
    }

    private func updateEncodedPreview(_ frame: Data) {
        lastEncodedFrameHex = frame.map { String(format: "%02X", $0) }.joined(separator: " ")
        if protocolConfig.protocolKind == .heroRideGuide {
            let ascii = String(bytes: frame, encoding: .ascii)?
                .replacingOccurrences(of: "\n", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            lastEncodedFrameASCII = ascii
        } else {
            lastEncodedFrameASCII = ""
        }
    }

    private func sendRawFrameToPeripheral(_ frame: Data) {
        guard let peripheral = connectedPeripheral, let tx = txCharacteristic else { return }

        let writeType: CBCharacteristicWriteType = tx.properties.contains(.writeWithoutResponse)
            ? .withoutResponse
            : .withResponse

        // Chunk frames if larger than the peripheral's negotiated ATT MTU payload size.
        let maxChunk = max(20, peripheral.maximumWriteValueLength(for: writeType))
        if frame.count <= maxChunk {
            peripheral.writeValue(frame, for: tx, type: writeType)
        } else {
            var offset = 0
            while offset < frame.count {
                let end = min(offset + maxChunk, frame.count)
                let chunk = frame.subdata(in: offset..<end)
                peripheral.writeValue(chunk, for: tx, type: writeType)
                offset = end
            }
        }
        lastFrameSentAt = Date()
    }

    // MARK: - Hero RideGuide TIO Handshake & Timers

    @discardableResult
    private func detectAndStartHeroTIOIfAvailable(on peripheral: CBPeripheral) -> Bool {
        guard let services = peripheral.services else { return false }

        for profile in HeroTIOProfile.all {
            guard let service = services.first(where: { $0.uuid == profile.serviceUUID }),
                  let chars = service.characteristics else {
                continue
            }
            guard let dataRx = chars.first(where: { $0.uuid == profile.dataRxUUID }),
                  let dataTx = chars.first(where: { $0.uuid == profile.dataTxUUID }),
                  let creditsRx = chars.first(where: { $0.uuid == profile.creditsRxUUID }) else {
                continue
            }
            let creditsTx = chars.first(where: { $0.uuid == profile.creditsTxUUID })

            activeHeroProfile = profile
            activeHeroProfileName = profile.displayName
            txCharacteristic = dataRx
            notifyCharacteristic = dataTx
            creditsRxCharacteristic = creditsRx
            creditsTxCharacteristic = creditsTx

            activeTxCharacteristicUUID = dataRx.uuid.uuidString
            activeNotifyCharacteristicUUID = dataTx.uuid.uuidString
            activeCreditsRxCharacteristicUUID = creditsRx.uuid.uuidString
            activeCreditsTxCharacteristicUUID = creditsTx?.uuid.uuidString

            var updated = protocolConfig
            updated.serviceUUID = profile.serviceUUID.uuidString
            updated.txCharacteristicUUID = dataRx.uuid.uuidString
            updated.notifyCharacteristicUUID = dataTx.uuid.uuidString
            updated.creditsRxCharacteristicUUID = creditsRx.uuid.uuidString
            updated.creditsTxCharacteristicUUID = creditsTx?.uuid.uuidString ?? ""
            updated.protocolKind = .heroRideGuide
            protocolConfig = updated
            onProtocolConfigUpdated?(updated)

            creditRetryCount = 0
            startHeroTIOHandshake(on: peripheral)
            return true
        }
        return false
    }

    private func startHeroTIOHandshake(on peripheral: CBPeripheral) {
        cancelTimers()
        pendingCreditsToGrant = 0
        isCreditWriteInFlight = false

        // Exact Hero RideGuide TIO sequence:
        // 1. Enable Indications on Credits TX (00000004 / 36E8614B)
        // 2. Enable Notifications on Data TX (00000002 / B792A4BB)
        // 3. Write 0x0A (10) with response to Credits RX (00000003 / F535DD6E) -> triggers iOS PIN bonding if needed
        if let creditsTx = creditsTxCharacteristic, creditsTx.properties.contains(.indicate) || creditsTx.properties.contains(.notify) {
            heroHandshakeState = .enablingCreditsIndicate
            peripheral.setNotifyValue(true, for: creditsTx)
        } else if let dataTx = notifyCharacteristic {
            heroHandshakeState = .enablingDataNotify
            peripheral.setNotifyValue(true, for: dataTx)
        } else {
            grantInitialCredits(on: peripheral)
        }
    }

    private func grantInitialCredits(on peripheral: CBPeripheral) {
        guard let creditsRx = creditsRxCharacteristic else {
            markHeroHandshakeReady()
            return
        }
        heroHandshakeState = .grantingInitialCredits
        isCreditWriteInFlight = true
        let writeType: CBCharacteristicWriteType = creditsRx.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data([Self.initialCreditsGrant]), for: creditsRx, type: writeType)

        handshakeFallbackTask?.cancel()
        handshakeFallbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.handshakeFallbackNs)
            guard !Task.isCancelled, let self else { return }
            if case .grantingInitialCredits = self.heroHandshakeState {
                self.markHeroHandshakeReady()
            }
        }

        if writeType == .withoutResponse {
            isCreditWriteInFlight = false
            markHeroHandshakeReady()
        }
    }

    private func markHeroHandshakeReady() {
        handshakeFallbackTask?.cancel()
        handshakeFallbackTask = nil
        let wasReady = heroHandshakeState.isReady
        heroHandshakeState = .ready
        guard !wasReady else { return }

        // Immediately push phone status so the cluster leaves "Pair Waiting Bluetooth".
        if lastPayload.isNavigating {
            sendEncodedFrame(makeHeroEncoder().navigationFrame(lastPayload))
            ensureNavRepeatTimerRunning()
        } else {
            sendPhoneStatusNow()
            // Match Hero RideGuide's retransmit (+1.5 s) so the LCD reliably accepts the connected status.
            initialStatusRetryTask?.cancel()
            initialStatusRetryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled, let self, self.isHeroTIOConnected, self.heroHandshakeState.isReady else { return }
                if !self.lastPayload.isNavigating {
                    self.sendPhoneStatusNow()
                }
            }
        }
        ensureKeepaliveTimerRunning()
    }

    private func enqueueCreditReplenish(count: Int = 1) {
        guard isHeroTIOConnected, creditsRxCharacteristic != nil else { return }
        pendingCreditsToGrant = min(255, pendingCreditsToGrant + count)
        flushPendingCreditsIfPossible()
    }

    private func flushPendingCreditsIfPossible() {
        guard !isCreditWriteInFlight,
              pendingCreditsToGrant > 0,
              heroHandshakeState.isReady,
              let peripheral = connectedPeripheral,
              let creditsRx = creditsRxCharacteristic else {
            return
        }
        let amount = UInt8(min(pendingCreditsToGrant, 255))
        pendingCreditsToGrant -= Int(amount)
        isCreditWriteInFlight = true
        let writeType: CBCharacteristicWriteType = creditsRx.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data([amount]), for: creditsRx, type: writeType)
        if writeType == .withoutResponse {
            isCreditWriteInFlight = false
        }
    }

    private func ensureNavRepeatTimerRunning() {
        guard repeatNavTask == nil else { return }
        repeatNavTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.navRepeatIntervalNs)
                guard !Task.isCancelled, let self else { break }
                guard self.connectionState.isConnected,
                      !self.isSimulating,
                      self.isHeroTIOConnected,
                      self.heroHandshakeState.isReady,
                      self.lastPayload.isNavigating else {
                    break
                }
                let frame = self.makeHeroEncoder().navigationFrame(self.lastPayload)
                self.sendEncodedFrame(frame)
            }
            self?.repeatNavTask = nil
        }
    }

    private func stopNavRepeatTimer() {
        repeatNavTask?.cancel()
        repeatNavTask = nil
    }

    private func ensureKeepaliveTimerRunning() {
        guard keepaliveTask == nil else { return }
        keepaliveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.keepaliveIntervalNs)
                guard !Task.isCancelled, let self else { break }
                guard self.connectionState.isConnected,
                      !self.isSimulating,
                      self.isHeroTIOConnected,
                      self.heroHandshakeState.isReady else {
                    break
                }
                if !self.lastPayload.isNavigating && Date().timeIntervalSince(self.lastFrameSentAt) >= 2.8 {
                    self.sendPhoneStatusNow()
                }
            }
            self?.keepaliveTask = nil
        }
    }

    private func cancelTimers() {
        handshakeFallbackTask?.cancel()
        handshakeFallbackTask = nil
        initialStatusRetryTask?.cancel()
        initialStatusRetryTask = nil
        repeatNavTask?.cancel()
        repeatNavTask = nil
        keepaliveTask?.cancel()
        keepaliveTask = nil
        clearFollowupTask?.cancel()
        clearFollowupTask = nil
    }

    private func handleIncomingHeroData(_ data: Data) {
        let bytes = Array(data)
        // Expected shape: 0x0A 0x41 <code> ... 0x0A
        if bytes.count >= 3 {
            let code = bytes[2]
            switch code {
            case 0x35: // '5' (53) = console reports UART_CONNECTED
                lastConsoleEvent = "ACK enlace (0x35)"
                markHeroHandshakeReady()
            case 0x00:
                lastConsoleEvent = "Heartbeat consola"
            case 0x0A:
                lastConsoleEvent = "Botón: contestar llamada"
            case 0x0F:
                lastConsoleEvent = "Botón: colgar llamada"
            case 0x23:
                lastConsoleEvent = "Botón: play/pausa música"
            case 0x28:
                lastConsoleEvent = "Botón: siguiente pista"
            case 0x2D:
                lastConsoleEvent = "Botón: pista anterior"
            case 0x32:
                lastConsoleEvent = "Botón: silencio"
            case 0x37:
                lastConsoleEvent = "Botón: subir vol. llamada"
            case 0x3C:
                lastConsoleEvent = "Botón: bajar vol. llamada"
            case 0x41:
                lastConsoleEvent = "Botón: subir vol. música"
            case 0x46:
                lastConsoleEvent = "Botón: bajar vol. música"
            default:
                lastConsoleEvent = String(format: "Código consola: 0x%02X", code)
            }
        }
        enqueueCreditReplenish(count: 1)
    }

    private func resetGATTState() {
        cancelTimers()
        txCharacteristic = nil
        notifyCharacteristic = nil
        creditsRxCharacteristic = nil
        creditsTxCharacteristic = nil
        activeHeroProfile = nil
        activeHeroProfileName = nil
        heroHandshakeState = .inactive
        activeTxCharacteristicUUID = nil
        activeNotifyCharacteristicUUID = nil
        activeCreditsRxCharacteristicUUID = nil
        activeCreditsTxCharacteristicUUID = nil
        dashboardSupportsANCS = false
        discoveredCharacteristics.removeAll()
        characteristicsByKey.removeAll()
        pendingCharacteristicDiscoveries = 0
        pendingCreditsToGrant = 0
        isCreditWriteInFlight = false
        creditRetryCount = 0
        lastReceivedFrameHex = ""
        lastConsoleEvent = ""
    }

    private func upsertDiscovered(_ device: DiscoveredDashboard) {
        if let idx = discoveredDevices.firstIndex(where: { $0.id == device.id }) {
            discoveredDevices[idx] = device
        } else {
            discoveredDevices.append(device)
        }
        discoveredDevices.sort { lhs, rhs in
            if lhs.isAlreadyPaired != rhs.isAlreadyPaired {
                return lhs.isAlreadyPaired && !rhs.isAlreadyPaired
            }
            if lhs.isLikelyXpulseOrMoto != rhs.isLikelyXpulseOrMoto {
                return lhs.isLikelyXpulseOrMoto && !rhs.isLikelyXpulseOrMoto
            }
            return lhs.rssi > rhs.rssi
        }
    }

    private func applyConfiguredCharacteristics(on peripheral: CBPeripheral) {
        let txUUID = CBUUID(safeString: protocolConfig.txCharacteristicUUID)
        let notifyUUID = CBUUID(safeString: protocolConfig.notifyCharacteristicUUID)

        for item in discoveredCharacteristics {
            guard let char = characteristicsByKey[item.id] else { continue }
            if let txUUID, char.uuid == txUUID, item.isWritable {
                txCharacteristic = char
                activeTxCharacteristicUUID = item.characteristicUUID
            }
            if let notifyUUID, char.uuid == notifyUUID, item.isNotifiable {
                notifyCharacteristic = char
                activeNotifyCharacteristicUUID = item.characteristicUUID
                peripheral.setNotifyValue(true, for: char)
            }
        }
    }

    private func stateDescription(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOff: return "Bluetooth apagado"
        case .unauthorized: return "Permiso de Bluetooth denegado"
        case .unsupported: return "Bluetooth LE no compatible"
        case .resetting: return "Reiniciando Bluetooth..."
        case .unknown: return "Inicializando Bluetooth..."
        case .poweredOn: return "Bluetooth listo"
        @unknown default: return "Estado de Bluetooth desconocido"
        }
    }
}

extension DashboardBluetoothService: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            guard !self.isSimulating else { return }
            if state == .poweredOn {
                if let reconnectId = self.pendingReconnectId {
                    self.performReconnect(uuid: reconnectId, using: central)
                } else if self.pendingScan {
                    self.beginScan(with: central)
                } else if case .bluetoothUnavailable = self.connectionState {
                    self.connectionState = .idle
                }
            } else {
                self.connectionState = .bluetoothUnavailable(self.stateDescription(state))
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
              let first = peripherals.first else { return }
        let name = first.name ?? "Tablero"
        Task { @MainActor in
            self.connectedPeripheral = first
            first.delegate = self
            self.connectionState = .discoveringServices(name)
            first.discoverServices(nil)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (peripheral.name?.isEmpty == false ? peripheral.name : nil)
            ?? (advertisedName?.isEmpty == false ? advertisedName : nil)
            ?? "Dispositivo BLE"
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map(\.uuidString) ?? []
        let rssiValue = RSSI.intValue == 127 ? -100 : RSSI.intValue

        let device = DiscoveredDashboard(
            id: peripheral.identifier,
            name: name,
            rssi: rssiValue,
            advertisedServiceUUIDs: serviceUUIDs,
            isAlreadyPaired: false
        )
        Task { @MainActor in
            self.peripheralsById[peripheral.identifier] = peripheral
            self.upsertDiscovered(device)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let name = peripheral.name ?? "Tablero BLE"
        let deviceId = peripheral.identifier.uuidString
        Task { @MainActor in
            guard self.connectedPeripheral?.identifier == peripheral.identifier else { return }
            self.resetGATTState()
            self.connectionState = .discoveringServices(name)

            var updated = self.protocolConfig
            updated.lastDeviceId = deviceId
            updated.lastDeviceName = name
            self.protocolConfig = updated
            self.onProtocolConfigUpdated?(updated)

            if self.protocolConfig.autoDiscoverAllServices {
                peripheral.discoverServices(nil)
            } else if let serviceUUID = CBUUID(safeString: self.protocolConfig.serviceUUID) {
                peripheral.discoverServices([serviceUUID])
            } else {
                peripheral.discoverServices(nil)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "No se pudo conectar"
        Task { @MainActor in
            guard self.connectedPeripheral?.identifier == peripheral.identifier else { return }
            self.connectedPeripheral = nil
            self.resetGATTState()
            self.connectionState = .disconnected(reason: msg)
            self.onConnectionChanged?(false, false)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "Moto desconectada"
        Task { @MainActor in
            guard self.connectedPeripheral?.identifier == peripheral.identifier else { return }
            self.connectedPeripheral = nil
            self.resetGATTState()
            self.connectionState = .disconnected(reason: msg)
            self.onConnectionChanged?(false, false)
        }
    }
}

extension DashboardBluetoothService: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            Task { @MainActor in
                guard self.connectedPeripheral?.identifier == peripheral.identifier else { return }
                self.connectionState = .disconnected(reason: "Error BLE: \(error.localizedDescription)")
                self.centralManager?.cancelPeripheralConnection(peripheral)
                self.onConnectionChanged?(false, false)
            }
            return
        }
        guard let services = peripheral.services, !services.isEmpty else {
            Task { @MainActor in
                guard self.connectedPeripheral?.identifier == peripheral.identifier else { return }
                self.connectionState = .disconnected(reason: "El dispositivo no expone servicios GATT")
                self.centralManager?.cancelPeripheralConnection(peripheral)
            }
            return
        }
        let hasANCS = services.contains {
            $0.uuid.uuidString.caseInsensitiveCompare(Self.ancsServiceUUID) == .orderedSame
        }
        Task { @MainActor in
            self.dashboardSupportsANCS = hasANCS
            self.pendingCharacteristicDiscoveries = services.count
            for service in services {
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let serviceUUID = service.uuid.uuidString
        let characteristics = service.characteristics ?? []

        Task { @MainActor in
            guard self.connectedPeripheral?.identifier == peripheral.identifier else { return }

            if error == nil {
                for characteristic in characteristics {
                    let info = DiscoveredGATTCharacteristic(
                        serviceUUID: serviceUUID,
                        characteristicUUID: characteristic.uuid.uuidString,
                        canWrite: characteristic.properties.contains(.write),
                        canWriteWithoutResponse: characteristic.properties.contains(.writeWithoutResponse),
                        canNotify: characteristic.properties.contains(.notify),
                        canIndicate: characteristic.properties.contains(.indicate),
                        canRead: characteristic.properties.contains(.read)
                    )
                    self.characteristicsByKey[info.id] = characteristic
                    if !self.discoveredCharacteristics.contains(where: { $0.id == info.id }) {
                        self.discoveredCharacteristics.append(info)
                    }
                }
            }

            self.pendingCharacteristicDiscoveries = max(0, self.pendingCharacteristicDiscoveries - 1)
            guard self.pendingCharacteristicDiscoveries == 0 else { return }

            if !self.detectAndStartHeroTIOIfAvailable(on: peripheral) {
                self.applyConfiguredCharacteristics(on: peripheral)
            }

            let name = peripheral.name ?? self.protocolConfig.lastDeviceName ?? "Tablero BLE"
            self.connectionState = .connected(deviceName: name, isSimulated: false)
            self.onConnectionChanged?(true, false)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let charUUID = characteristic.uuid
        let errorDesc = error?.localizedDescription
        Task { @MainActor in
            guard self.connectedPeripheral?.identifier == peripheral.identifier,
                  let profile = self.activeHeroProfile else { return }

            if let errorDesc {
                print("[BLE] Notify state error on \(charUUID.uuidString): \(errorDesc)")
            }

            if charUUID == profile.creditsTxUUID,
               case .enablingCreditsIndicate = self.heroHandshakeState {
                if let dataTx = self.notifyCharacteristic {
                    self.heroHandshakeState = .enablingDataNotify
                    peripheral.setNotifyValue(true, for: dataTx)
                } else {
                    self.grantInitialCredits(on: peripheral)
                }
            } else if charUUID == profile.dataTxUUID,
                      case .enablingDataNotify = self.heroHandshakeState {
                self.grantInitialCredits(on: peripheral)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let hex = data.map { String(format: "%02X", $0) }.joined(separator: " ")
        let charUUID = characteristic.uuid
        Task { @MainActor in
            self.lastReceivedFrameHex = hex
            guard let profile = self.activeHeroProfile else { return }
            if charUUID == profile.dataTxUUID {
                self.handleIncomingHeroData(data)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let charUUID = characteristic.uuid
        let cbError = error as? CBATTError
        let errorDesc = error?.localizedDescription
        Task { @MainActor in
            guard self.connectedPeripheral?.identifier == peripheral.identifier else { return }

            if let profile = self.activeHeroProfile, charUUID == profile.creditsRxUUID {
                self.isCreditWriteInFlight = false
                if let cbError,
                   cbError.code == .insufficientEncryption || cbError.code == .insufficientAuthentication || cbError.code == .insufficientAuthorization {
                    self.handshakeFallbackTask?.cancel()
                    self.heroHandshakeState = .awaitingPairing("Empareja con el PIN del tablero en el aviso de iOS")
                    if self.creditRetryCount < 2 {
                        self.creditRetryCount += 1
                        Task { [weak self] in
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            guard !Task.isCancelled, let self, let p = self.connectedPeripheral else { return }
                            self.grantInitialCredits(on: p)
                        }
                    } else {
                        self.heroHandshakeState = .failed("Error de cifrado BLE. Olvida la moto en Ajustes > Bluetooth y vuelve a emparejar.")
                    }
                    return
                }
                if let errorDesc {
                    print("[BLE] Credit write error on \(charUUID.uuidString): \(errorDesc)")
                    return
                }
                if case .grantingInitialCredits = self.heroHandshakeState {
                    self.markHeroHandshakeReady()
                } else if case .awaitingPairing = self.heroHandshakeState {
                    self.markHeroHandshakeReady()
                } else {
                    self.flushPendingCreditsIfPossible()
                }
                return
            }

            if let errorDesc {
                print("[BLE] Write error on \(charUUID.uuidString): \(errorDesc)")
                if let cbError,
                   cbError.code == .insufficientEncryption || cbError.code == .insufficientAuthentication || cbError.code == .insufficientAuthorization {
                    self.heroHandshakeState = .awaitingPairing("Autoriza el enlace Bluetooth con el PIN del tablero")
                }
            }
        }
    }
}

extension CBUUID {
    /// Safely constructs a CBUUID only after validating 128-bit UUID or strict 16/32-bit hex format,
    /// avoiding CoreBluetooth's Objective-C NSException crash on malformed strings.
    convenience init?(safeString: String) {
        let trimmed = safeString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if UUID(uuidString: trimmed) != nil {
            self.init(string: trimmed)
            return
        }
        let hexSet = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        let isValidHex = trimmed.unicodeScalars.allSatisfy { hexSet.contains($0) }
        guard isValidHex && (trimmed.count == 4 || trimmed.count == 8) else {
            return nil
        }
        self.init(string: trimmed)
    }
}
