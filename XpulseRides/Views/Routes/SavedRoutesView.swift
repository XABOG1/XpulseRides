import SwiftUI

struct SavedRoutesView: View {
    @EnvironmentObject private var appState: AppState
    @State private var searchText = ""
    @State private var favoritesOnly = false
    @State private var showPlanner = false

    private var filteredRoutes: [PlannedRoute] {
        appState.savedRoutes.filter { route in
            if favoritesOnly && !route.isFavorite { return false }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if query.isEmpty { return true }
            return route.name.lowercased().contains(query)
                || route.originName.lowercased().contains(query)
                || route.destinationName.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if filteredRoutes.isEmpty {
                    ContentUnavailableView {
                        Label(favoritesOnly ? "Sin favoritas" : "Tu biblioteca está vacía", systemImage: "map")
                    } description: {
                        Text(favoritesOnly
                             ? "Marca tus rutas preferidas con la estrella para encontrarlas rápido."
                             : "Planea tu primer recorrido con varias paradas y guárdalo para consultarlo sin conexión.")
                    } actions: {
                        Button("Planear ruta") {
                            showPlanner = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        Section {
                            Text("Tus rutas y trazados quedan guardados localmente. Las zonas de OpenStreetMap ya visitadas también se guardan en caché para uso sin conexión.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }

                        ForEach(filteredRoutes) { route in
                            NavigationLink {
                                RouteDetailView(route: route)
                            } label: {
                                routeRow(route)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    appState.deleteRoute(id: route.id)
                                } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    appState.toggleFavorite(routeId: route.id)
                                } label: {
                                    Label(route.isFavorite ? "Quitar" : "Favorita", systemImage: route.isFavorite ? "star.slash" : "star.fill")
                                }
                                .tint(AppTheme.warning)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Rutas guardadas")
            .searchable(text: $searchText, prompt: "Buscar ruta o destino")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        favoritesOnly.toggle()
                    } label: {
                        Image(systemName: favoritesOnly ? "star.fill" : "star")
                            .foregroundStyle(favoritesOnly ? AppTheme.warning : AppTheme.textPrimary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showPlanner = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showPlanner) {
                RoutePlannerSheet { calculated in
                    appState.saveRoute(calculated)
                }
                .environmentObject(appState)
            }
        }
    }

    private func routeRow(_ route: PlannedRoute) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            RoutePreviewMap(coordinates: route.polyline, waypoints: route.waypoints, mapStyle: appState.settings.mapStyle, height: 110)

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(route.name)
                            .font(.headline)
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        if route.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption)
                                .foregroundStyle(AppTheme.warning)
                        }
                    }

                    Text("\(route.originName) → \(route.destinationName)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)

                    HStack(spacing: 12) {
                        Label(RideFormatters.distance(meters: route.totalDistanceMeters), systemImage: "road.lanes")
                        Label(RideFormatters.duration(seconds: route.expectedDurationSeconds), systemImage: "clock")
                        if route.intermediateStopsCount > 0 {
                            Label("\(route.intermediateStopsCount) paradas", systemImage: "mappin.and.ellipse")
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textTertiary)
                }
                Spacer()
            }
        }
        .padding(.vertical, 6)
    }
}
