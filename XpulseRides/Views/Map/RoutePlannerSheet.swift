import CoreLocation
import SwiftUI

struct RoutePlannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    let onRouteCalculated: (PlannedRoute) -> Void

    @State private var routeName = ""
    @State private var waypoints: [Waypoint] = []
    @State private var searchQuery = ""
    @State private var searchResults: [Waypoint] = []
    @State private var isSearching = false
    @State private var isCalculating = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Nombre de la ruta") {
                    TextField("Ej. Paseo a la montaña", text: $routeName)
                }

                Section {
                    if waypoints.isEmpty {
                        Text("Agrega origen, paradas intermedias y destino en orden.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    } else {
                        ForEach(Array(waypoints.enumerated()), id: \.element.id) { index, stop in
                            HStack(spacing: 12) {
                                Image(systemName: stopIcon(for: index))
                                    .foregroundStyle(stopColor(for: index))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(stop.name)
                                        .font(.subheadline.weight(.semibold))
                                    if !stop.subtitle.isEmpty {
                                        Text(stop.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .onDelete { offsets in
                            waypoints.remove(atOffsets: offsets)
                        }
                        .onMove { source, destination in
                            waypoints.move(fromOffsets: source, toOffset: destination)
                        }
                    }

                    Button {
                        addCurrentLocationAsStop()
                    } label: {
                        Label("Usar mi ubicación actual", systemImage: "location.fill")
                            .foregroundStyle(AppTheme.accent)
                    }
                } header: {
                    HStack {
                        Text("Paradas (\(waypoints.count))")
                        Spacer()
                        if waypoints.count > 1 {
                            EditButton()
                                .font(.caption)
                        }
                    }
                }

                Section("Buscar lugar o parada") {
                    HStack(spacing: 8) {
                        TextField("Ciudad, dirección o punto de interés...", text: $searchQuery)
                            .submitLabel(.search)
                            .onSubmit {
                                performSearch()
                            }
                        Button {
                            performSearch()
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(AppTheme.accent)
                        }
                        .disabled(searchQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if isSearching {
                        HStack {
                            ProgressView()
                            Text("Buscando lugares...")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }

                    ForEach(searchResults) { candidate in
                        Button {
                            waypoints.append(candidate)
                            searchResults = []
                            searchQuery = ""
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    if !candidate.subtitle.isEmpty {
                                        Text(candidate.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.textSecondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.danger)
                    }
                }

                Section {
                    Button {
                        calculateRoute()
                    } label: {
                        HStack {
                            Spacer()
                            if isCalculating {
                                ProgressView()
                                    .tint(.white)
                                Text("Calculando...")
                                    .padding(.leading, 8)
                            } else {
                                Image(systemName: "map.fill")
                                Text("Calcular ruta")
                                    .fontWeight(.bold)
                            }
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(waypoints.count >= 2 ? AppTheme.accent : AppTheme.surfaceElevated)
                    .disabled(waypoints.count < 2 || isCalculating)
                }
            }
            .navigationTitle("Planear ruta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onAppear {
                if waypoints.isEmpty, let loc = appState.locationService.currentLocation {
                    waypoints.append(
                        Waypoint(
                            name: "Mi ubicación",
                            subtitle: "Punto de salida",
                            point: GeoPoint(location: loc)
                        )
                    )
                }
            }
        }
    }

    private func stopIcon(for index: Int) -> String {
        if index == 0 { return "circle.inset.filled" }
        if index == waypoints.count - 1 { return "flag.checkered" }
        return "mappin.circle.fill"
    }

    private func stopColor(for index: Int) -> Color {
        if index == 0 { return AppTheme.success }
        if index == waypoints.count - 1 { return AppTheme.accent }
        return AppTheme.info
    }

    private func addCurrentLocationAsStop() {
        if appState.locationService.isDeniedOrRestricted {
            errorMessage = "Permiso de ubicación desactivado. Actívalo en Ajustes del iPhone."
            return
        }
        guard let loc = appState.locationService.currentLocation else {
            appState.locationService.refreshLocation()
            errorMessage = "Obteniendo tu señal GPS real. Intenta de nuevo en unos segundos."
            return
        }
        errorMessage = nil
        waypoints.append(
            Waypoint(
                name: waypoints.isEmpty ? "Mi ubicación" : "Ubicación actual",
                subtitle: String(format: "%.4f, %.4f", loc.coordinate.latitude, loc.coordinate.longitude),
                point: GeoPoint(location: loc)
            )
        )
    }

    private func performSearch() {
        errorMessage = nil
        isSearching = true
        let region = appState.currentMapRegion
        Task {
            defer { isSearching = false }
            do {
                let results = try await appState.routingService.searchPlaces(query: searchQuery, region: region)
                searchResults = results
                if results.isEmpty {
                    errorMessage = "No se encontraron coincidencias para \"\(searchQuery)\"."
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func calculateRoute() {
        errorMessage = nil
        isCalculating = true
        Task {
            defer { isCalculating = false }
            do {
                let route = try await appState.routingService.calculateRoute(name: routeName, waypoints: waypoints)
                onRouteCalculated(route)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
