import SwiftUI
import UniformTypeIdentifiers

struct TripDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    let trip: RecordedTrip

    @State private var gpxExportURL: URL?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RoutePreviewMap(
                    coordinates: trip.samples,
                    strokeColor: trip.mode == .guided ? AppTheme.accent : AppTheme.info,
                    mapStyle: appState.settings.mapStyle,
                    height: 230
                )

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    MetricCard(
                        title: "Distancia",
                        value: RideFormatters.distance(meters: trip.stats.distanceMeters),
                        icon: "road.lanes"
                    )
                    MetricCard(
                        title: "Duración",
                        value: RideFormatters.duration(seconds: trip.stats.durationSeconds),
                        icon: "clock.fill",
                        tint: AppTheme.info
                    )
                    MetricCard(
                        title: "Vel. promedio",
                        value: RideFormatters.speed(kmh: trip.stats.averageSpeedKmh),
                        icon: "speedometer",
                        tint: AppTheme.success
                    )
                    MetricCard(
                        title: "Vel. máxima",
                        value: RideFormatters.speed(kmh: trip.stats.maxSpeedKmh),
                        icon: "flame.fill",
                        tint: AppTheme.danger
                    )
                    MetricCard(
                        title: "Combustible ref.",
                        value: RideFormatters.fuel(liters: trip.fuelEstimate.liters),
                        icon: "fuelpump.fill",
                        tint: AppTheme.warning
                    )
                    MetricCard(
                        title: "Desnivel +",
                        value: String(format: "%.0f m", trip.stats.elevationGainMeters),
                        icon: "mountain.2.fill",
                        tint: AppTheme.info
                    )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Estimación referencial de combustible")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Calculada con \(String(format: "%.1f", trip.fuelEstimate.kmPerLiterUsed)) km/L (configurable en Moto → Ajustes).")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    if let cost = trip.fuelEstimate.estimatedCost {
                        Text("Costo aproximado: \(RideFormatters.currency(amount: cost, symbol: appState.settings.currencySymbol))")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.warning)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .rideCardStyle()

                if let exportURL = gpxExportURL {
                    ShareLink(item: exportURL) {
                        Label("Exportar trazado GPX", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AppTheme.surfaceElevated)
                            .foregroundStyle(AppTheme.textPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(16)
        }
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle(trip.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    appState.deleteTrip(id: trip.id)
                    dismiss()
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(AppTheme.danger)
                }
            }
        }
        .onAppear {
            prepareGPXFile()
        }
    }

    private func prepareGPXFile() {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sanitized = trip.title
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        let baseName = sanitized.isEmpty ? "XpulseRide_\(trip.id.uuidString.prefix(8))" : sanitized
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(baseName).gpx")
        try? trip.toGPX().write(to: url, atomically: true, encoding: .utf8)
        gpxExportURL = url
    }
}
