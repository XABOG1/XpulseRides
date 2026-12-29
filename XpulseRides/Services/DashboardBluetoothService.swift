import Combine
import CoreBluetooth
import Foundation

/// CoreBluetooth central manager for motorcycle dashboards, plus an integrated Simulator mode
/// so riders can test navigation HUDs and automatic trip recording without physical hardware.
@MainActor
final class DashboardBluetoothService: NSObject, ObservableObject {
    @Published private(set) var connectionState: DashboardConnectionState = .idle
    @Published private(set) var discoveredDevices: [DiscoveredDashboard] = []
    @Published private(set) var lastPayload: DashboardTurnPayload = .idle
    @Published private(set) var lastEncodedFrameHex: String = ""
    @Published private(set) var protocolConfig: BLEProtocolConfig

    var onConnectionChanged: ((Bool, Bool) -> Void)?

    private var encoder: any DashboardFrameEncoder
    private var centralManager: CBCentralManager?
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var txCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var isSimulating = false

    init(
        protocolConfig: BLEProtocolConfig = .template,
        encoder: any DashboardFrameEncoder = TemplateDashboardEncoder()
    ) {
        self.protocolConfig = protocolConfig
        self.encoder = encoder
        super.init()
    }

    func updateProtocolConfig(_ config: BLEProtocolConfig) {
        self.protocolConfig = config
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
        guard manager.state == .poweredOn else {
            connectionState = .bluetoothUnavailable(stateDescription(manager.state))
            return
        }

        connectionState = .scanning
        let services: [CBUUID]?
        if protocolConfig.requireServiceFilterDuringScan, let serviceUUID = CBUUID(safeString: protocolConfig.serviceUUID) {
            services = [serviceUUID]
        } else {
            services = nil
        }

        manager.scanForPeripherals(withServices: services, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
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
        connectedPeripheral = peripheral
        peripheral.delegate = self
        connectionState = .connecting(device.name)
        ensureCentralManager().connect(peripheral, options: nil)
    }

    func connectSimulator() {
        stopScan()
        if let peripheral = connectedPeripheral {
            centralManager?.cancelPeripheralConnection(peripheral)
            connectedPeripheral = nil
            txCharacteristic = nil
            notifyCharacteristic = nil
        }
        isSimulating = true
        connectionState = .connected(deviceName: "Tablero Simulado", isSimulated: true)
        onConnectionChanged?(true, true)
    }

    func disconnect() {
        stopScan()
        if isSimulating {
            isSimulating = false
            lastPayload = .idle
            connectionState = .idle
            onConnectionChanged?(false, true)
            return
        }
        if let peripheral = connectedPeripheral {
            centralManager?.cancelPeripheralConnection(peripheral)
        }
        connectedPeripheral = nil
        txCharacteristic = nil
        notifyCharacteristic = nil
        lastPayload = .idle
        connectionState = .idle
        onConnectionChanged?(false, false)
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
        peripheral.writeValue(frame, for: tx, type: writeType)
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
            if state != .poweredOn {
                self.connectionState = .bluetoothUnavailable(self.stateDescription(state))
            } else if case .bluetoothUnavailable = self.connectionState {
                self.connectionState = .idle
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
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Dispositivo BLE"
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map(\.uuidString) ?? []
        let device = DiscoveredDashboard(
            id: peripheral.identifier,
            name: name,
            rssi: RSSI.intValue,
            advertisedServiceUUIDs: serviceUUIDs
        )
        Task { @MainActor in
            self.peripheralsById[peripheral.identifier] = peripheral
            if let idx = self.discoveredDevices.firstIndex(where: { $0.id == device.id }) {
                self.discoveredDevices[idx] = device
            } else {
                self.discoveredDevices.append(device)
                self.discoveredDevices.sort { $0.rssi > $1.rssi }
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let name = peripheral.name ?? "Tablero"
        Task { @MainActor in
            self.connectionState = .discoveringServices(name)
            if let serviceUUID = CBUUID(safeString: self.protocolConfig.serviceUUID) {
                peripheral.discoverServices([serviceUUID])
            } else {
                peripheral.discoverServices(nil)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "No se pudo conectar"
        Task { @MainActor in
            self.connectedPeripheral = nil
            self.connectionState = .disconnected(reason: msg)
            self.onConnectionChanged?(false, false)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "Moto desconectada"
        Task { @MainActor in
            self.connectedPeripheral = nil
            self.txCharacteristic = nil
            self.notifyCharacteristic = nil
            self.connectionState = .disconnected(reason: msg)
            self.onConnectionChanged?(false, false)
        }
    }
}

extension DashboardBluetoothService: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            Task { @MainActor in
                self.connectionState = .disconnected(reason: "Error BLE: \(error.localizedDescription)")
                self.onConnectionChanged?(false, false)
            }
            return
        }
        guard let services = peripheral.services, !services.isEmpty else {
            Task { @MainActor in
                self.connectionState = .disconnected(reason: "No se encontró el servicio GATT configurado")
                self.centralManager?.cancelPeripheralConnection(peripheral)
            }
            return
        }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristics = service.characteristics else { return }
        Task { @MainActor in
            let txUUID = CBUUID(safeString: self.protocolConfig.txCharacteristicUUID)
            let notifyUUID = CBUUID(safeString: self.protocolConfig.notifyCharacteristicUUID)

            for characteristic in characteristics {
                if characteristic.uuid == txUUID {
                    self.txCharacteristic = characteristic
                }
                if characteristic.uuid == notifyUUID {
                    self.notifyCharacteristic = characteristic
                    if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                        peripheral.setNotifyValue(true, for: characteristic)
                    }
                }
            }

            if self.txCharacteristic != nil {
                let name = peripheral.name ?? "Tablero BLE"
                self.connectionState = .connected(deviceName: name, isSimulated: false)
                self.onConnectionChanged?(true, false)
            } else {
                self.connectionState = .disconnected(reason: "Característica TX no encontrada")
                self.centralManager?.cancelPeripheralConnection(peripheral)
            }
        }
    }
}

private extension CBUUID {
    convenience init?(safeString: String) {
        let trimmed = safeString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, UUID(uuidString: trimmed) != nil || trimmed.count == 4 || trimmed.count == 8 else {
            return nil
        }
        self.init(string: trimmed)
    }
}
