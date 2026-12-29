import SwiftUI

struct TripHistoryView: View {
    @EnvironmentObject private var appState: AppState

    private var totalDistanceMeters: Double {
        appState.recordedTrips.reduce(0) { $0 + $1.stats.distanceMeters }
    }

    private var totalDurationSeconds: TimeInterval {
        appState.recordedTrips.reduce(0) { $0 + $1.stats.durationSeconds }
    }

    private var totalFuelLiters: Double {
        appState.recordedTrips.reduce(0) { $0 + $1.fuelEstimate.liters }
    }

    var body: some View {
        NavigationStack {
            Group {
                if appState.recordedTrips.isEmpty {
                    ContentUnavailableView(
                        "Aún no hay viajes registrados",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Conecta el tablero (o el simulador) y rueda: tus trayectos se guardarán automáticamente con velocidad y consumo estimado.")
                    )
                } else {
                    List {
                        Section("Resumen acumulado") {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                summaryTile(title: "Total", value: RideFormatters.distance(meters: totalDistanceMeters))
                                summaryTile(title: "Tiempo", value: RideFormatters.duration(seconds: totalDurationSeconds))
                                summaryTile(title: "Gasolina", value: RideFormatters.fuel(liters: totalFuelLiters))
                            }
                            .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                        }

                        Section("Historial de viajes (\(appState.recordedTrips.count))") {
                            ForEach(appState.recordedTrips) { trip in
                                NavigationLink {
                                    TripDetailView(trip: trip)
                                } label: {
                                    tripRow(trip)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        appState.deleteTrip(id: trip.id)
                                    } label: {
                                        Label("Eliminar", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Historial")
        }
    }

    private func summaryTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(AppTheme.accent)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            Text(title)
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AppTheme.surfaceElevated)
        )
    }

    private func tripRow(_ trip: RecordedTrip) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(trip.title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text(trip.mode.displayName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(trip.mode == .guided ? AppTheme.accent : AppTheme.info)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill((trip.mode == .guided ? AppTheme.accent : AppTheme.info).opacity(0.16))
                    )
            }

            Text(RideFormatters.dateTime(trip.startedAt))
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)

            HStack(spacing: 14) {
                Label(RideFormatters.distance(meters: trip.stats.distanceMeters), systemImage: "road.lanes")
                Label(RideFormatters.duration(seconds: trip.stats.durationSeconds), systemImage: "clock")
                Label(RideFormatters.speed(kmh: trip.stats.averageSpeedKmh), systemImage: "speedometer")
                Label(RideFormatters.fuel(liters: trip.fuelEstimate.liters), systemImage: "fuelpump")
            }
            .font(.caption2)
            .foregroundStyle(AppTheme.textTertiary)
        }
        .padding(.vertical, 4)
    }
}
