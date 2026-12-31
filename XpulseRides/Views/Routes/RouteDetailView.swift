import SwiftUI

struct RouteDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    let route: PlannedRoute

    private var currentRoute: PlannedRoute {
        appState.savedRoutes.first(where: { $0.id == route.id }) ?? route
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RoutePreviewMap(
                    coordinates: currentRoute.polyline,
                    waypoints: currentRoute.waypoints,
                    mapStyle: appState.settings.mapStyle,
                    height: 220
                )

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    MetricCard(
                        title: "Distancia",
                        value: RideFormatters.distance(meters: currentRoute.totalDistanceMeters),
                        icon: "road.lanes"
                    )
                    MetricCard(
                        title: "Duración est.",
                        value: RideFormatters.duration(seconds: currentRoute.expectedDurationSeconds),
                        icon: "clock.fill",
                        tint: AppTheme.info
                    )
                    MetricCard(
                        title: "Paradas",
                        value: "\(currentRoute.waypoints.count)",
                        icon: "mappin.and.ellipse",
                        tint: AppTheme.success
                    )
                    MetricCard(
                        title: "Gasolina ref.",
                        value: RideFormatters.fuel(liters: currentRoute.estimatedFuelLiters(kmPerLiter: appState.settings.fuelEfficiencyKmPerLiter)),
                        icon: "fuelpump.fill",
                        tint: AppTheme.warning
                    )
                }

                Button {
                    _ = appState.startNavigation(route: currentRoute)
                } label: {
                    HStack {
                        Image(systemName: "location.north.fill")
                        Text("Iniciar navegación")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AppTheme.accent)
                    .foregroundStyle(AppTheme.onAccent)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                if !currentRoute.waypoints.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Recorrido planificado")
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)

                        ForEach(Array(currentRoute.waypoints.enumerated()), id: \.element.id) { index, stop in
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(AppTheme.onAccent)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(index == 0 ? AppTheme.success : (index == currentRoute.waypoints.count - 1 ? AppTheme.accent : AppTheme.info)))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(stop.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    if !stop.subtitle.isEmpty {
                                        Text(stop.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                    .rideCardStyle()
                }

                if !currentRoute.instructions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Indicaciones (\(currentRoute.instructions.count))")
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)

                        ForEach(currentRoute.instructions) { step in
                            HStack(alignment: .top, spacing: 12) {
                                ManeuverSymbolView(maneuver: step.maneuver, color: AppTheme.accent, size: 24)
                                    .frame(width: 28, height: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(step.instruction)
                                        .font(.subheadline)
                                        .foregroundStyle(AppTheme.textPrimary)
                                    HStack(spacing: 6) {
                                        Text(step.maneuver.displayName)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(AppTheme.textTertiary)
                                        if step.distanceMeters >= 5 {
                                            Text("· \(RideFormatters.distance(meters: step.distanceMeters))")
                                                .font(.caption)
                                                .foregroundStyle(AppTheme.textSecondary)
                                        }
                                    }
                                }
                            }
                            Divider().background(AppTheme.border)
                        }
                    }
                    .rideCardStyle()
                }
            }
            .padding(16)
        }
        .background(AppTheme.background.ignoresSafeArea())
        .navigationTitle(currentRoute.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    appState.toggleFavorite(routeId: currentRoute.id)
                } label: {
                    Image(systemName: currentRoute.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(currentRoute.isFavorite ? AppTheme.warning : AppTheme.textPrimary)
                }
                Button(role: .destructive) {
                    appState.deleteRoute(id: currentRoute.id)
                    dismiss()
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(AppTheme.danger)
                }
            }
        }
    }
}
