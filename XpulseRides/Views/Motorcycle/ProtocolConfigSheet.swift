import SwiftUI

struct ProtocolConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var serviceUUID = ""
    @State private var txUUID = ""
    @State private var notifyUUID = ""
    @State private var creditsRxUUID = ""
    @State private var creditsTxUUID = ""
    @State private var filterOnScan = false
    @State private var autoDiscoverAll = true
    @State private var autoReconnect = true
    @State private var protocolKind: DashboardProtocolKind = .heroRideGuide
    @State private var heroFrameMode: HeroNavigationFrameMode = .extended191
    @State private var heroUseNearTurnLowercase = false
    @State private var heroRiderName = "XpulseRides"

    var body: some View {
        NavigationStack {
            Form {
                Section("Protocolo Hero RideGuide (Xpulse 200 / 210)") {
                    Text("Xpulse Rides detecta automáticamente el servicio Telit Terminal I/O (`FEFB` en Xpulse 200 y `E837D9A2` en modelos recientes), ejecuta el handshake de créditos e indicaciones, dispara el emparejamiento con PIN de iOS si falta y envía indicaciones en formato ASCII Hero RideGuide cada 800 ms.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)

                    Picker("Protocolo", selection: $protocolKind) {
                        ForEach(DashboardProtocolKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }

                    if protocolKind == .heroRideGuide {
                        Picker("Formato de trama", selection: $heroFrameMode) {
                            ForEach(HeroNavigationFrameMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        Toggle("Minúscula cuando falta < 200 m", isOn: $heroUseNearTurnLowercase)
                        TextField("Nombre en estado del tablero (máx. 15)", text: $heroRiderName)
                            .autocorrectionDisabled()
                    }
                }

                Section("Perfiles rápidos") {
                    ForEach(BLEProtocolPreset.allCases) { preset in
                        Button(preset.title) {
                            let cfg = preset.config
                            serviceUUID = cfg.serviceUUID
                            txUUID = cfg.txCharacteristicUUID
                            notifyUUID = cfg.notifyCharacteristicUUID
                            creditsRxUUID = cfg.creditsRxCharacteristicUUID
                            creditsTxUUID = cfg.creditsTxCharacteristicUUID
                            filterOnScan = cfg.requireServiceFilterDuringScan
                            autoDiscoverAll = cfg.autoDiscoverAllServices
                            autoReconnect = cfg.autoReconnect
                            protocolKind = cfg.protocolKind
                            heroFrameMode = cfg.heroFrameMode
                        }
                    }
                }

                Section("UUIDs de servicio y características") {
                    TextField("Service UUID (vacío = todos)", text: $serviceUUID)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Data RX / TX Write UUID", text: $txUUID)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Data TX / Notify UUID", text: $notifyUUID)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Credits RX Write UUID (Hero TIO)", text: $creditsRxUUID)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Credits TX Indicate UUID (Hero TIO)", text: $creditsTxUUID)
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
                        let cleanName = HeroRideGuideEncoder.sanitizeName(heroRiderName, maxLength: 15)
                        updated.bleConfig = BLEProtocolConfig(
                            serviceUUID: serviceUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            txCharacteristicUUID: txUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            notifyCharacteristicUUID: notifyUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            creditsRxCharacteristicUUID: creditsRxUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            creditsTxCharacteristicUUID: creditsTxUUID.trimmingCharacters(in: .whitespacesAndNewlines),
                            requireServiceFilterDuringScan: filterOnScan,
                            autoDiscoverAllServices: autoDiscoverAll,
                            autoReconnect: autoReconnect,
                            protocolKind: protocolKind,
                            heroFrameMode: heroFrameMode,
                            heroUseNearTurnLowercase: heroUseNearTurnLowercase,
                            heroRiderName: cleanName,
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
                creditsRxUUID = cfg.creditsRxCharacteristicUUID
                creditsTxUUID = cfg.creditsTxCharacteristicUUID
                filterOnScan = cfg.requireServiceFilterDuringScan
                autoDiscoverAll = cfg.autoDiscoverAllServices
                autoReconnect = cfg.autoReconnect
                protocolKind = cfg.protocolKind
                heroFrameMode = cfg.heroFrameMode
                heroUseNearTurnLowercase = cfg.heroUseNearTurnLowercase
                heroRiderName = cfg.heroRiderName
            }
        }
    }
}
