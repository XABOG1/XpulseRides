import Combine
import CoreBluetooth
import Foundation

/// CoreBluetooth central manager tailored for pairing with a Hero Xpulse 200 console or custom BLE HUDs,
/// with full GATT auto-discovery, already-paired device lookup, MTU-safe writes, RX logging,
/// saved auto-reconnect, and an integrated Simulator mode.
@MainActor
final class DashboardBluetoothService: NSObject, ObservableObject {
    @Published private(set) var connectionState: DashboardConnectionState = .idle
    @Published private(set) var discoveredDevices: [DiscoveredDashboard] = []
    @Published private(set) var discoveredCharacteristics: [DiscoveredGATTCharacteristic] = []
    @Published private(set) var lastPayload: DashboardTurnPayload = .idle
    @Published private(set) var lastEncodedFrameHex: String = ""
    @Published private(set) var lastReceivedFrameHex: String = ""
    @Published private(set) var activeTxCharacteristicUUID: String?
    @Published private(set) var activeNotifyCharacteristicUUID: String?
    @Published private(set) var protocolConfig: BLEProtocolConfig

    /// Callback signature: (isConnected, isSimulated)
    var onConnectionChanged: ((Bool, Bool) -> Void)?
    /// Fired when the rider pairs with a real peripheral or assigns GATT UUIDs so AppState persists settings.
    var onProtocolConfigUpdated: ((BLEProtocolConfig) -> Void)?

    private var encoder: any DashboardFrameEncoder
    private var centralManager: CBCentralManager?
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var characteristicsByKey: [String: CBCharacteristic] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var txCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var isSimulating = false
    private var pendingScan = false
    private var pendingReconnectId: UUID?
    private var pendingCharacteristicDiscoveries = 0
    private var scanTimeoutTask: Task<Void, Never>?

    init(
        protocolConfig: BLEProtocolConfig = .xpulse200Default,
        encoder: any DashboardFrameEncoder = TemplateDashboardEncoder()
    ) {
        self.protocolConfig = protocolConfig
        self.encoder = encoder
        super.init()
    }

    var needsTXCharacteristicSelection: Bool {
        guard case .connected(_, let simulated) = connectionState, !simulated else { return false }
        return txCharacteristic == nil
    }

    func updateProtocolConfig(_ config: BLEProtocolConfig) {
        self.protocolConfig = config
        if let peripheral = connectedPeripheral, !isSimulating {
            applyConfiguredCharacteristics(on: peripheral)
        }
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

        // Include peripherals already paired/connected at the iOS system level (e.g. Xpulse 200 paired in Settings)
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

        if let serviceUUID = CBUUID(safeString: protocolConfig.serviceUUID) {
            retrieved.append(contentsOf: manager.retrieveConnectedPeripherals(withServices: [serviceUUID]))
        }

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
        lastPayload = payload
        let frame = encoder.encode(payload)
        lastEncodedFrameHex = frame.map { String(format: "%02X", $0) }.joined(separator: " ")

        guard connectionState.isConnected, !isSimulating else { return }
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
    }

    private func resetGATTState() {
        txCharacteristic = nil
        notifyCharacteristic = nil
        activeTxCharacteristicUUID = nil
        activeNotifyCharacteristicUUID = nil
        discoveredCharacteristics.removeAll()
        characteristicsByKey.removeAll()
        pendingCharacteristicDiscoveries = 0
        lastReceivedFrameHex = ""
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

        // If no TX characteristic matched by UUID, stay connected so the user can pick one in GATT inspector.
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

            // Save last paired device for quick reconnection.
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
        Task { @MainActor in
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

            self.applyConfiguredCharacteristics(on: peripheral)

            // Stay connected even if no preset TX UUID matched so the user can inspect/pick
            // the Xpulse 200's real GATT characteristics directly inside the Moto tab.
            let name = peripheral.name ?? self.protocolConfig.lastDeviceName ?? "Tablero BLE"
            self.connectionState = .connected(deviceName: name, isSimulated: false)
            self.onConnectionChanged?(true, false)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let hex = data.map { String(format: "%02X", $0) }.joined(separator: " ")
        Task { @MainActor in
            self.lastReceivedFrameHex = hex
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let error else { return }
        Task { @MainActor in
            print("[BLE] Write error on \(characteristic.uuid.uuidString): \(error.localizedDescription)")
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
