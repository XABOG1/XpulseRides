import SwiftUI

struct MotorcycleView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showProtocolConfig = false
    @State private var showSettings = false
    @State private var showGATTInspector = false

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
                    if btService.isHeroTIOConnected {
                        heroTestCard
                    }
                    controlsCard
                    notificationsCard
                    glossaryLinkCard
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
                Text("Protocolo Hero RideGuide (Telit FEFB / E837D9A2) con enlace TIO automático, adaptadores XR v1 y modo Simulador.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if btService.isHeroTIOConnected {
                heroHandshakeBanner
            } else if btService.needsTXCharacteristicSelection {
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

    private var heroHandshakeBanner: some View {
        let tint: Color
        let icon: String
        switch btService.heroHandshakeState {
        case .ready:
            tint = AppTheme.success
            icon = "checkmark.circle.fill"
        case .awaitingPairing:
            tint = AppTheme.warning
            icon = "lock.shield.fill"
        case .failed:
            tint = AppTheme.danger
            icon = "exclamationmark.triangle.fill"
        default:
            tint = AppTheme.info
            icon = "arrow.triangle.2.circlepath"
        }

        return HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(btService.activeHeroProfileName ?? "Hero RideGuide")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                Text(btService.heroHandshakeState.label)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Spacer()
            if !btService.heroHandshakeState.isReady {
                Button("Reintentar") {
                    btService.retryHeroHandshake()
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(tint)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.12)))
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
                ManeuverSymbolView(maneuver: payload.maneuver, color: payload.maneuver == .reroute ? AppTheme.warning : AppTheme.accent, size: 38)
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

            if let alert = appState.notificationBridge.activeAlert ?? btService.lastNotificationAlert {
                HStack(spacing: 8) {
                    Image(systemName: alert.app.systemImage)
                        .foregroundStyle(AppTheme.success)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(alert.app.displayName)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.success)
                        Text(alert.compactSummary)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.success.opacity(0.14)))
            }

            if !btService.lastEncodedFrameASCII.isEmpty {
                Text("TX ASCII: \(btService.lastEncodedFrameASCII)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(AppTheme.accent.opacity(0.95))
                    .lineLimit(2)
            }
            if !btService.lastEncodedFrameHex.isEmpty {
                Text("TX BLE: \(btService.lastEncodedFrameHex)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AppTheme.textTertiary)
                    .lineLimit(2)
            }
            if !btService.lastNotificationFrameHex.isEmpty {
                Text("TX XN: \(btService.lastNotificationFrameHex)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AppTheme.success.opacity(0.85))
                    .lineLimit(2)
            }
            if !btService.lastReceivedFrameHex.isEmpty {
                Text("RX BLE: \(btService.lastReceivedFrameHex)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AppTheme.info.opacity(0.85))
                    .lineLimit(2)
            }
            if !btService.lastConsoleEvent.isEmpty {
                Text("Consola: \(btService.lastConsoleEvent)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(AppTheme.success.opacity(0.9))
            }
        }
        .rideCardStyle()
    }

    private var heroTestCard: some View {
        let modeBinding = Binding<HeroNavigationFrameMode>(
            get: { btService.protocolConfig.heroFrameMode },
            set: { btService.updateHeroFrameMode($0) }
        )
        let nearLowerBinding = Binding<Bool>(
            get: { btService.protocolConfig.heroUseNearTurnLowercase },
            set: { btService.updateHeroNearTurnLowercase($0) }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Prueba del tablero Hero")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text(btService.protocolConfig.heroFrameMode.shortTitle)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(AppTheme.accent)
            }

            Text("Si tu Xpulse 200 no dibuja el símbolo con el formato actual, cambia el formato de trama y toca un giro de prueba (con la moto detenida).")
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)

            Picker("Formato de trama", selection: modeBinding) {
                ForEach(HeroNavigationFrameMode.allCases) { mode in
                    Text(mode.shortTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Letra minúscula a menos de 200 m", isOn: nearLowerBinding)
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                testButton(title: "← Izq", icon: "arrow.turn.up.left") {
                    btService.sendTestTurn(.left)
                    appState.showToast("Prueba enviada: Girar izquierda")
                }
                testButton(title: "↑ Recto", icon: "arrow.up") {
                    btService.sendTestTurn(.straight)
                    appState.showToast("Prueba enviada: Recto")
                }
                testButton(title: "→ Der", icon: "arrow.turn.up.right") {
                    btService.sendTestTurn(.right)
                    appState.showToast("Prueba enviada: Girar derecha")
                }
                testButton(title: "↻ Rotonda", icon: "arrow.triangle.2.circlepath") {
                    btService.sendTestTurn(.roundaboutRight)
                    appState.showToast("Prueba enviada: Rotonda")
                }
                testButton(title: "🏁 Fin", icon: "flag.checkered") {
                    btService.sendTestTurn(.arrive)
                    appState.showToast("Prueba enviada: Destino")
                }
                testButton(title: "Estado Tel", icon: "iphone.radiowaves.left.and.right") {
                    btService.sendPhoneStatusNow()
                    appState.showToast("Estado de teléfono enviado")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rideCardStyle()
    }

    private func testButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.bold))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.surfaceElevated))
            .foregroundStyle(AppTheme.textPrimary)
        }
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
                        ProgressView().tint(AppTheme.onAccent)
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
                .foregroundStyle(AppTheme.onAccent)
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

    private var notificationsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("WhatsApp y WA Business", systemImage: "message.badge.filled.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                if btState.isConnected && !btState.isSimulated {
                    Text(btService.dashboardSupportsANCS ? "ANCS activo" : "Sin ANCS GATT")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill((btService.dashboardSupportsANCS ? AppTheme.success : AppTheme.warning).opacity(0.2)))
                        .foregroundStyle(btService.dashboardSupportsANCS ? AppTheme.success : AppTheme.warning)
                }
            }

            Text("En iOS ninguna app externa puede leer notificaciones de WhatsApp directamente. Para recibir WhatsApp y WhatsApp Business en el tablero de tu Xpulse 200 (incluso con pantalla bloqueada):")
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)

            VStack(alignment: .leading, spacing: 4) {
                Text("1. Empareja tu Xpulse 200 en Ajustes del iPhone → Bluetooth.")
                Text("2. Pulsa (i) junto al tablero y activa \"Compartir notificaciones del sistema\".")
                Text("3. En Ajustes → Notificaciones, habilita WhatsApp y WhatsApp Business en Pantalla bloqueada y Centro de notificaciones.")
            }
            .font(.caption2)
            .foregroundStyle(AppTheme.textSecondary)

            Text("Para receptores BLE propios (ESP32 / HUD), la app envía paquetes XN vía enlace xpulserides://notify?app=whatsapp&from=...&msg=...")
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textTertiary)

            HStack(spacing: 10) {
                Button {
                    appState.sendTestNotification(app: .whatsapp)
                } label: {
                    Label("Probar WhatsApp", systemImage: "paperplane.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.success.opacity(0.18))
                        .foregroundStyle(AppTheme.success)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button {
                    appState.sendTestNotification(app: .whatsappBusiness)
                } label: {
                    Label("Probar WA Business", systemImage: "briefcase.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.info.opacity(0.18))
                        .foregroundStyle(AppTheme.info)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rideCardStyle()
    }

    private var glossaryLinkCard: some View {
        NavigationLink {
            SymbolGlossaryView()
                .environmentObject(appState)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.accentSoft)
                        .frame(width: 42, height: 42)
                    ManeuverSymbolView(maneuver: .forkRight, color: AppTheme.accent, size: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Glosario de símbolos")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Ver y probar los \(ManeuverType.glossaryOrder.count) íconos de Hero RideGuide en el tablero")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .rideCardStyle(padding: 12)
        }
        .buttonStyle(.plain)
    }

    private var gattInspectorCard: some View {
        let content = VStack(alignment: .leading, spacing: 10) {
            if btService.discoveredCharacteristics.isEmpty {
                Text("Esperando lista de características del dispositivo...")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            } else {
                Text(btService.isHeroTIOConnected
                     ? "Canales Hero TIO asignados automáticamente. Solo cámbialos si usas un adaptador distinto."
                     : "Asigna la característica de escritura (TX) para enviar datos y opcionalmente Notify (RX) para escuchar respuestas del tablero.")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)

                ForEach(btService.discoveredCharacteristics) { char in
                    let isTx = btService.activeTxCharacteristicUUID == char.characteristicUUID
                    let isNotify = btService.activeNotifyCharacteristicUUID == char.characteristicUUID
                    let isCreditsRx = btService.activeCreditsRxCharacteristicUUID == char.characteristicUUID
                    let isCreditsTx = btService.activeCreditsTxCharacteristicUUID == char.characteristicUUID
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(char.characteristicUUID)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if isCreditsRx {
                                badge("Credits RX", color: AppTheme.success)
                            } else if isCreditsTx {
                                badge("Credits TX", color: AppTheme.warning)
                            }
                        }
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
                                        .foregroundStyle(isTx ? AppTheme.onAccent : AppTheme.accent)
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

        return Group {
            if btService.isHeroTIOConnected {
                DisclosureGroup("Servicios GATT detectados (\(btService.discoveredCharacteristics.count))", isExpanded: $showGATTInspector) {
                    content.padding(.top, 8)
                }
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Servicios GATT detectados (\(btService.discoveredCharacteristics.count))")
                        .font(.headline)
                        .foregroundStyle(AppTheme.textPrimary)
                    content
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rideCardStyle()
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.2)))
            .foregroundStyle(color)
    }

    private var scannerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dispositivos encontrados (\(btService.discoveredDevices.count))")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)

            if btService.discoveredDevices.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Enciende el switch de tu Xpulse 200 y activa el Bluetooth.")
                    Text("2. Cuando el tablero muestre \"Pair Waiting Bluetooth\", conéctalo aquí y acepta el PIN que aparece en el tablero.")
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
                                        badge("Vinculado", color: AppTheme.success)
                                    } else if device.isLikelyXpulseOrMoto {
                                        badge("Moto / Xpulse", color: AppTheme.accent)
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
        case .connected(_, let simulated):
            if simulated { return AppTheme.info }
            if btService.isHeroTIOConnected && !btService.heroHandshakeState.isReady {
                return AppTheme.warning
            }
            return AppTheme.success
        case .scanning, .connecting, .discoveringServices: return AppTheme.warning
        case .disconnected, .bluetoothUnavailable: return AppTheme.danger
        case .idle: return AppTheme.textTertiary
        }
    }
}
