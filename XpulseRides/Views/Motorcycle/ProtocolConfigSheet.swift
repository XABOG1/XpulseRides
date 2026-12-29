import SwiftUI

struct ProtocolConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var serviceUUID = ""
    @State private var txUUID = ""
    @State private var notifyUUID = ""
    @State private var filterOnScan = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Xpulse Rides usa una capa BLE genérica e independiente. Introduce aquí los UUIDs GATT de tu propio adaptador o receptor BLE compatible (por ejemplo, un prototipo ESP32 o el perfil documentado de tu hardware).")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Section("UUIDs de servicio y características") {
                    TextField("Service UUID", text: $serviceUUID)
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
                    Toggle("Filtrar por Service UUID al escanear", isOn: $filterOnScan)
                }

                Section("Valores de ejemplo") {
                    Button("Restaurar plantilla genérica") {
                        serviceUUID = BLEProtocolConfig.template.serviceUUID
                        txUUID = BLEProtocolConfig.template.txCharacteristicUUID
                        notifyUUID = BLEProtocolConfig.template.notifyCharacteristicUUID
                        filterOnScan = false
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
                            requireServiceFilterDuringScan: filterOnScan
                        )
                        appState.updateSettings(updated)
                        appState.showToast("Perfil BLE actualizado")
                        dismiss()
                    }
                }
            }
            .onAppear {
                serviceUUID = appState.settings.bleConfig.serviceUUID
                txUUID = appState.settings.bleConfig.txCharacteristicUUID
                notifyUUID = appState.settings.bleConfig.notifyCharacteristicUUID
                filterOnScan = appState.settings.bleConfig.requireServiceFilterDuringScan
            }
        }
    }
}
