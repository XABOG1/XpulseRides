import SwiftUI

struct MotorcycleView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showProtocolConfig = false
    @State private var showSettings = false

    private var btService: DashboardBluetoothService {
        appState.bluetoothService
    }

    private var btState: DashboardConnectionState {
        btService.connectionState
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    connectionHeroCard
                    liveHUDPreviewCard
                    controlsCard
                    if btState.isConnected && !btState.isSimulated {
                        gattInspectorCard
                    }
                    scannerSection
                }
                .padding(16)
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Mi Moto")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showProtocolConfig = true
                    } label: {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                    }
                    .accessibilityLabel("Configurar perfil BLE")

                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .accessibilityLabel("Ajustes")
                }
            }
            .sheet(isPresented: $showProtocolConfig) {
                ProtocolConfigSheet()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(appState)
            }
        }
    }

    private var connectionHeroCard: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(heroTint.opacity(0.18))
                    .frame(width: 78, height: 78)
                Image(systemName: btState.isConnected ? "checkmark.seal.fill" : "dot.radiowaves.left.and.right")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(heroTint)
            }

            VStack(spacing: 4) {
                Text(btState.statusLabel)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text("Compatible con emparejamiento BLE para Xpulse 200 (auto-detección GATT), adaptadores propios y modo Simulador.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if btService.needsTXCharacteristicSelection {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(AppTheme.warning)
                    Text("Emparejado. Selecciona abajo la característica TX del tablero para enviar indicaciones.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.warning)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.warning.opacity(0.12)))
            }

            if btState.isConnected {
                Button(role: .destructive) {
                    btService.disconnect()
                } label: {
                    Label("Desconectar", systemImage: "xmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AppTheme.danger.opacity(0.2))
                        .foregroundStyle(AppTheme.danger)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .rideCardStyle()
    }

    private var liveHUDPreviewCard: some View {
        let payload = btService.lastPayload
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Vista previa del tablero")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text(payload.isNavigating ? "En ruta" : "Espera")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(payload.isNavigating ? AppTheme.accent : AppTheme.textTertiary)
            }

            HStack(spacing: 16) {
                Image(systemName: payload.maneuver.systemImage)
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 58, height: 58)
                    .background(RoundedRectangle(cornerRadius: 12).fill(AppTheme.background))

                VStack(alignment: .leading, spacing: 4) {
                    Text(RideFormatters.distance(meters: Double(payload.distanceToTurnMeters)))
                        .font(.title2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(payload.roadName)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(payload.currentSpeedKmh)")
                        .font(.title.weight(.black).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("km/h")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }

            if !btService.lastEncodedFrameHex.isEmpty {
                Text("TX BLE: \(btService.lastEncodedFrameHex)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AppTheme.textTertiary)
                    .lineLimit(2)
            }
            if !btService.lastReceivedFrameHex.isEmpty {
                Text("RX BLE: \(btService.lastReceivedFrameHex)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AppTheme.info.opacity(0.85))
                    .lineLimit(2)
            }
        }
        .rideCardStyle()
    }

    private var controlsCard: some View {
        VStack(spacing: 10) {
            Button {
                if case .scanning = btState {
                    btService.stopScan()
                } else {
                    btService.startScan()
                }
            } label: {
                HStack {
                    if case .scanning = btState {
                        ProgressView().tint(.white)
                        Text("Detener búsqueda BLE")
                    } else {
                        Image(systemName: "magnifyingglass")
                        Text("Buscar Xpulse 200 / tablero BLE")
                    }
                }
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(AppTheme.accent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let lastName = btService.protocolConfig.lastDeviceName,
               btService.protocolConfig.lastDeviceId != nil,
               !btState.isConnected {
                Button {
                    btService.reconnectLastDevice()
                } label: {
                    Label("Reconectar: \(lastName)", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AppTheme.success.opacity(0.18))
                        .foregroundStyle(AppTheme.success)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Button {
                btService.connectSimulator()
            } label: {
                Label("Usar modo Simulador (sin moto)", systemImage: "cpu.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(AppTheme.surfaceElevated)
                    .foregroundStyle(AppTheme.info)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .rideCardStyle()
    }

    private var gattInspectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Servicios GATT detectados (\(btService.discoveredCharacteristics.count))")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
            }

            if btService.discoveredCharacteristics.isEmpty {
                Text("Esperando lista de características del dispositivo...")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            } else {
                Text("Asigna la característica de escritura (TX) para enviar datos y opcionalmente Notify (RX) para escuchar respuestas del tablero.")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)

                ForEach(btService.discoveredCharacteristics) { char in
                    let isTx = btService.activeTxCharacteristicUUID == char.characteristicUUID
                    let isNotify = btService.activeNotifyCharacteristicUUID == char.characteristicUUID
                    VStack(alignment: .leading, spacing: 6) {
                        Text(char.characteristicUUID)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("Servicio: \(char.serviceUUID) · \(char.propertiesSummary)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(AppTheme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        HStack(spacing: 8) {
                            if char.isWritable {
                                Button {
                                    btService.selectTxCharacteristic(char)
                                    appState.showToast("TX guardado: \(char.characteristicUUID.prefix(8))")
                                } label: {
                                    Text(isTx ? "TX Activo" : "Usar como TX")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(isTx ? AppTheme.accent : AppTheme.surfaceElevated))
                                        .foregroundStyle(isTx ? .white : AppTheme.accent)
                                }
                            }
                            if char.isNotifiable {
                                Button {
                                    btService.selectNotifyCharacteristic(char)
                                    appState.showToast("RX Notify activo")
                                } label: {
                                    Text(isNotify ? "Notify Activo" : "Usar Notify")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(isNotify ? AppTheme.info : AppTheme.surfaceElevated))
                                        .foregroundStyle(isNotify ? .white : AppTheme.info)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    Divider().background(AppTheme.border)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rideCardStyle()
    }

    private var scannerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dispositivos encontrados (\(btService.discoveredDevices.count))")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)

            if btService.discoveredDevices.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Enciende el switch de tu Xpulse 200 y activa el Bluetooth.")
                    Text("2. Si ya la vinculaste en Ajustes del iPhone, aparecerá arriba al buscar.")
                    Text("3. Pulsa \"Buscar Xpulse 200 / tablero BLE\" o usa el modo Simulador.")
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
            } else {
                ForEach(btService.discoveredDevices) { device in
                    Button {
                        btService.connect(to: device)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: device.isLikelyXpulseOrMoto ? "bicycle" : "wave.3.right")
                                .foregroundStyle(device.isAlreadyPaired ? AppTheme.success : (device.isLikelyXpulseOrMoto ? AppTheme.accent : AppTheme.textSecondary))
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(device.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    if device.isAlreadyPaired {
                                        Text("Vinculado")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(AppTheme.success.opacity(0.2)))
                                            .foregroundStyle(AppTheme.success)
                                    } else if device.isLikelyXpulseOrMoto {
                                        Text("Moto / Xpulse")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(AppTheme.accent.opacity(0.2)))
                                            .foregroundStyle(AppTheme.accent)
                                    }
                                }
                                Text(device.rssi == 0 ? "Dispositivo emparejado en iOS" : "RSSI: \(device.rssi) dBm")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textSecondary)
                                if !device.advertisedServiceUUIDs.isEmpty {
                                    Text("Servicios: \(device.advertisedServiceUUIDs.joined(separator: ", "))")
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(AppTheme.textTertiary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text("Conectar")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppTheme.accent)
                        }
                        .padding(.vertical, 6)
                    }
                    Divider().background(AppTheme.border)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rideCardStyle()
    }

    private var heroTint: Color {
        switch btState {
        case .connected(_, let simulated): return simulated ? AppTheme.info : AppTheme.success
        case .scanning, .connecting, .discoveringServices: return AppTheme.warning
        case .disconnected, .bluetoothUnavailable: return AppTheme.danger
        case .idle: return AppTheme.textTertiary
        }
    }
}
