import SwiftUI

struct DashboardStatusPill: View {
    let state: DashboardConnectionState
    let isRecording: Bool
    var action: (() -> Void)? = nil

    private var dotColor: Color {
        switch state {
        case .connected(_, let simulated):
            return simulated ? AppTheme.info : AppTheme.success
        case .scanning, .connecting, .discoveringServices:
            return AppTheme.warning
        case .bluetoothUnavailable, .disconnected:
            return AppTheme.danger
        case .idle:
            return AppTheme.textTertiary
        }
    }

    private var shortLabel: String {
        switch state {
        case .connected(_, let simulated):
            return simulated ? "Simulador" : "Tablero"
        case .scanning:
            return "Buscando..."
        case .connecting, .discoveringServices:
            return "Conectando..."
        case .bluetoothUnavailable:
            return "BT apagado"
        case .disconnected:
            return "Desconectado"
        case .idle:
            return "Sin moto"
        }
    }

    var body: some View {
        Button {
            action?()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
                Text(shortLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                if isRecording {
                    Circle()
                        .fill(AppTheme.danger)
                        .frame(width: 7, height: 7)
                    Text("REC")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.danger)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(AppTheme.surface.opacity(0.95))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
