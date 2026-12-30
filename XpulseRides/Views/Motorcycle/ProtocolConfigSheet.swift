import SwiftUI

struct ProtocolConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var serviceUUID = ""
    @State private var txUUID = ""
    @State private var notifyUUID = ""
    @State private var filterOnScan = false
    @State private var autoDiscoverAll = true
    @State private var autoReconnect = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Emparejamiento con Xpulse 200") {
                    Text("El protocolo binario propietario de Hero MotoCorp (RideGuide) no es público. Xpulse Rides permite emparejarse con el tablero BLE de tu Xpulse 200 en modo de auto-detección GATT para leer sus servicios reales, seleccionar las características TX/Notify desde la pestaña Moto y guardar la conexión.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Section("Perfiles rápidos") {
                    ForEach(BLEProtocolPreset.allCases) { preset in
                        Button(preset.title) {
                            let cfg = preset.config
                            serviceUUID = cfg.serviceUUID
                            txUUID = cfg.txCharacteristicUUID
                            notifyUUID = cfg.notifyCharacteristicUUID
                            filterOnScan = cfg.requireServiceFilterDuringScan
                            autoDiscoverAll = cfg.autoDiscoverAllServices
                            autoReconnect = cfg.autoReconnect
                        }
                    }
                }

                Section("UUIDs de servicio y características") {
                    TextField("Service UUID (vacío = todos)", text: $serviceUUID)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("TX Write Characteristic UUID", text: $txUUID)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Notify/Indicate Characteristic UUID", text: $notifyUUID)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Toggle("Auto-descubrir todos los servicios GATT", isOn: $autoDiscoverAll)
                    Toggle("Filtrar por Service UUID al escanear", isOn: $filterOnScan)
                    Toggle("Reconectar automáticamente última moto", isOn: $autoReconnect)
                }

                if appState.settings.bleConfig.lastDeviceId != nil {
                    Section("Último dispositivo vinculado") {
                        Text(appState.settings.bleConfig.lastDeviceName ?? "Dispositivo BLE")
                            .font(.subheadline)
                        Button("Olvidar dispositivo guardado", role: .destructive) {
                            var updated = appState.settings
                            updated.bleConfig.lastDeviceId = nil
                            updated.bleConfig.lastDeviceName = nil
                            appState.updateSettings(updated)
                            appState.showToast("Dispositivo olvidado")
                        }
                    }
                }
            }
            .navigationTitle("Perfil BLE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        var updated = appState.settings
                        updated.bleConfig = BLEProtocolConfig(
                            serviceUUID: serviceUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            txCharacteristicUUID: txUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            notifyCharacteristicUUID: notifyUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            requireServiceFilterDuringScan: filterOnScan,
                            autoDiscoverAllServices: autoDiscoverAll,
                            autoReconnect: autoReconnect,
                            lastDeviceId: appState.settings.bleConfig.lastDeviceId,
                            lastDeviceName: appState.settings.bleConfig.lastDeviceName
                        )
                        appState.updateSettings(updated)
                        appState.showToast("Perfil BLE actualizado")
                        dismiss()
                    }
                }
            }
            .onAppear {
                let cfg = appState.settings.bleConfig
                serviceUUID = cfg.serviceUUID
                txUUID = cfg.txCharacteristicUUID
                notifyUUID = cfg.notifyCharacteristicUUID
                filterOnScan = cfg.requireServiceFilterDuringScan
                autoDiscoverAll = cfg.autoDiscoverAllServices
                autoReconnect = cfg.autoReconnect
            }
        }
    }
}
