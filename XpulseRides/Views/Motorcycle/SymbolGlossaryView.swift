import SwiftUI

/// Interactive glossary of all 20 Hero RideGuide navigation symbols.
/// Tapping any symbol sends a live test frame (using the real Hero RideGuide letter code) to the connected cluster / simulator.
struct SymbolGlossaryView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            Section {
                Text("Toca cualquier símbolo para enviarlo al tablero Hero Xpulse 200 (o al Simulador) y verificar cómo se muestra con el formato de trama actual (\(appState.bluetoothService.protocolConfig.heroFrameMode.shortTitle)).")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .listRowBackground(AppTheme.surface)
            }

            Section("Simbología Hero RideGuide (\(ManeuverType.glossaryOrder.count))") {
                ForEach(ManeuverType.glossaryOrder, id: \.self) { maneuver in
                    let letter = String(HeroRideGuideEncoder.turnLetter(for: maneuver))
                    Button {
                        appState.bluetoothService.sendTestTurn(maneuver)
                        appState.showToast("Enviado: \(maneuver.displayName) (\(letter))")
                    } label: {
                        HStack(spacing: 14) {
                            ManeuverSymbolView(maneuver: maneuver, color: AppTheme.textPrimary, size: 32)
                                .frame(width: 48, height: 48)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(maneuver == .reroute ? AppTheme.warning.opacity(0.22) : AppTheme.accentSoft)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(maneuver.displayName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("Código RideGuide: \(letter)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AppTheme.accent)
                            }

                            Spacer()

                            Image(systemName: "paperplane.fill")
                                .font(.caption)
                                .foregroundStyle(AppTheme.accent)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(AppTheme.surface)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle("Glosario de símbolos")
        .navigationBarTitleDisplayMode(.inline)
    }
}
