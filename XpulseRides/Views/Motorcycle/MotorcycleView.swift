import SwiftUI

struct MotorcycleView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showProtocolConfig = false
    @State private var showSettings = false

    private var btState: DashboardConnectionState {
        appState.bluetoothService.connectionState
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    connectionHeroCard
                    liveHUDPreviewCard
                    controlsCard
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
                    .accessibilityLabel("Configurar UUIDs BLE")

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
                Text("Perfil BLE genérico configurable · Compatible con simulador y tableros GATT propios")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if btState.isConnected {
                Button(role: .destructive) {
                    appState.bluetoothService.disconnect()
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
        let payload = appState.bluetoothService.lastPayload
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

            if !appState.bluetoothService.lastEncodedFrameHex.isEmpty {
                Text("Trama BLE: \(appState.bluetoothService.lastEncodedFrameHex)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AppTheme.textTertiary)
                    .lineLimit(2)
            }
        }
        .rideCardStyle()
    }

    private var controlsCard: some View {
        VStack(spacing: 10) {
            Button {
                if case .scanning = btState {
                    appState.bluetoothService.stopScan()
                } else {
                    appState.bluetoothService.startScan()
                }
            } label: {
                HStack {
                    if case .scanning = btState {
                        ProgressView().tint(.white)
                        Text("Detener búsqueda BLE")
                    } else {
                        Image(systemName: "magnifyingglass")
                        Text("Buscar tablero Bluetooth LE")
                    }
                }
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(AppTheme.accent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                appState.bluetoothService.connectSimulator()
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

    private var scannerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dispositivos encontrados (\(appState.bluetoothService.discoveredDevices.count))")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)

            if appState.bluetoothService.discoveredDevices.isEmpty {
                Text("Pulsa \"Buscar tablero Bluetooth LE\" cerca de tu moto o usa el modo Simulador para probar la navegación y el registro automático.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            } else {
                ForEach(appState.bluetoothService.discoveredDevices) { device in
                    Button {
                        appState.bluetoothService.connect(to: device)
                    } label: {
                        HStack {
                            Image(systemName: "wave.3.right")
                                .foregroundStyle(AppTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("RSSI: \(device.rssi) dBm")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textSecondary)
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
