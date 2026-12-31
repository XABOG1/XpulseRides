import SwiftUI

struct ActiveNavigationOverlay: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(appState.isRecalculatingRoute ? AppTheme.warning : AppTheme.accent)
                    .frame(width: 60, height: 60)
                if appState.isRecalculatingRoute {
                    ProgressView()
                        .tint(AppTheme.onAccent)
                        .scaleEffect(1.2)
                } else {
                    Image(systemName: appState.currentInstruction?.maneuver.systemImage ?? "arrow.up")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(AppTheme.onAccent)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                if appState.isRecalculatingRoute {
                    Text("Recalculando...")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(AppTheme.warning)
                    Text("Buscando nueva ruta desde tu ubicación")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                } else {
                    Text(RideFormatters.distance(meters: appState.distanceToNextTurnMeters))
                        .font(.title2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(appState.currentInstruction?.instruction ?? "Continúa por la ruta")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            Button {
                appState.toggleVoiceGuidance()
            } label: {
                Image(systemName: appState.settings.voiceGuidanceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.title3)
                    .foregroundStyle(appState.settings.voiceGuidanceEnabled ? AppTheme.accent : AppTheme.textTertiary)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(AppTheme.surfaceElevated))
            }
        }
        .rideCardStyle(padding: 12)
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
