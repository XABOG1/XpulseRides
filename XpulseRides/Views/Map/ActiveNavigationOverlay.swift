import SwiftUI

struct ActiveNavigationOverlay: View {
    @EnvironmentObject private var appState: AppState

    private var badgeColor: Color {
        (appState.isOffRoute || appState.isRecalculatingRoute) ? AppTheme.warning : AppTheme.accent
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(badgeColor)
                        .frame(width: 60, height: 60)
                    if appState.isRecalculatingRoute {
                        ProgressView()
                            .tint(AppTheme.onAccent)
                            .scaleEffect(1.2)
                    } else {
                        ManeuverSymbolView(
                            maneuver: appState.displayedManeuver,
                            color: AppTheme.onAccent,
                            size: 38
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    if appState.isRecalculatingRoute {
                        Text("Recalculando...")
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(AppTheme.warning)
                        Text("Buscando nueva ruta desde tu ubicación")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(2)
                    } else {
                        Text(RideFormatters.distance(meters: appState.isOffRoute ? appState.distanceFromRouteMeters : appState.distanceToNextTurnMeters))
                            .font(.title2.weight(.heavy).monospacedDigit())
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(appState.displayedInstructionText)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(appState.isOffRoute ? AppTheme.warning : AppTheme.textSecondary)
                            .lineLimit(2)

                        if let preview = appState.nextTurnPreviewText, let upcoming = appState.currentInstruction {
                            HStack(spacing: 4) {
                                Text("Luego:")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(AppTheme.accent)
                                ManeuverSymbolView(maneuver: upcoming.maneuver, color: AppTheme.textSecondary, size: 13)
                                Text(preview)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Spacer(minLength: 4)

                VStack(spacing: 6) {
                    Button {
                        appState.toggleVoiceGuidance()
                    } label: {
                        Image(systemName: appState.settings.voiceGuidanceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.subheadline)
                            .foregroundStyle(appState.settings.voiceGuidanceEnabled ? AppTheme.accent : AppTheme.textTertiary)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(AppTheme.surfaceElevated))
                    }

                    if appState.isOffRoute && !appState.isRecalculatingRoute {
                        Button {
                            appState.manualReroute()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppTheme.onAccent)
                                .frame(width: 38, height: 28)
                                .background(Capsule().fill(AppTheme.warning))
                        }
                        .accessibilityLabel("Recalcular ruta")
                    }
                }
            }
            .rideCardStyle(padding: 12)

            if let alert = appState.notificationBridge.activeAlert {
                HStack(spacing: 10) {
                    Image(systemName: alert.app.systemImage)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.success)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(alert.app.displayName)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.success)
                        Text(alert.compactSummary)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        appState.notificationBridge.clear()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
                .rideCardStyle(padding: 10)
            }
        }
    }
}

struct ActiveNavigationBottomBar: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(RideFormatters.duration(seconds: appState.remainingDurationSeconds))
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(AppTheme.textPrimary)
                Text(RideFormatters.distance(meters: appState.remainingDistanceMeters) + " restantes")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(RideFormatters.speed(kmh: appState.locationService.currentSpeedKmh))
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(AppTheme.accent)
                Text(appState.bluetoothService.connectionState.isSimulated ? "HUD Simulado" : "HUD BLE")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Button(role: .destructive) {
                appState.stopNavigation()
            } label: {
                Text("Finalizar")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.onAccent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(AppTheme.danger)
                    .clipShape(Capsule(style: .continuous))
            }
        }
        .rideCardStyle(padding: 14)
    }
}
