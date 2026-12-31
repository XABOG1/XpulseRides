import CoreLocation
import MapKit
import SwiftUI

struct RoutePlannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    var initialDestination: Waypoint? = nil
    let onRouteCalculated: (PlannedRoute) -> Void

    @StateObject private var autocomplete = AddressAutocompleteService()
    @State private var routeName = ""
    @State private var waypoints: [Waypoint] = []
    @State private var searchQuery = ""
    @State private var fallbackResults: [Waypoint] = []
    @State private var isManualSearching = false
    @State private var isResolvingSuggestion = false
    @State private var isCalculating = false
    @State private var errorMessage: String?
    @State private var didSeedInitialStops = false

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
                                        .foregroundStyle(AppTheme.textPrimary)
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

                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(AppTheme.accent)
                        TextField("Dirección, calle o lugar (ej. Carrera 21 #23-57)", text: $searchQuery)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .onChange(of: searchQuery) { _, newValue in
                                errorMessage = nil
                                fallbackResults = []
                                autocomplete.region = appState.currentMapRegion ?? defaultUserRegion()
                                autocomplete.updateQuery(newValue)
                            }
                            .onSubmit {
                                performManualSearch()
                            }
                        if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                                fallbackResults = []
                                autocomplete.clear()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(AppTheme.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if autocomplete.isSearching || isManualSearching || isResolvingSuggestion {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(AppTheme.accent)
                            Text(isResolvingSuggestion ? "Agregando dirección..." : "Buscando sugerencias...")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }

                    // Live autocomplete suggestions as the rider types
                    ForEach(autocomplete.suggestions) { suggestion in
                        Button {
                            selectSuggestion(suggestion)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(AppTheme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                        .lineLimit(1)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(AppTheme.accent.opacity(0.85))
                            }
                            .padding(.vertical, 2)
                        }
                        .disabled(isResolvingSuggestion)
                    }

                    // Fallback full search results when pressing Search on keyboard
                    if autocomplete.suggestions.isEmpty {
                        ForEach(fallbackResults) { candidate in
                            Button {
                                waypoints.append(candidate)
                                fallbackResults = []
                                searchQuery = ""
                                autocomplete.clear()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .foregroundStyle(AppTheme.info)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.name)
                                            .font(.subheadline.weight(.semibold))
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
                } header: {
                    Text("Buscar destino o parada")
                } footer: {
                    Text("Escribe al menos 2 caracteres para ver sugerencias en tiempo real.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textTertiary)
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
                                    .tint(AppTheme.onAccent)
                                Text("Calculando...")
                                    .padding(.leading, 8)
                            } else {
                                Image(systemName: "map.fill")
                                Text("Calcular ruta")
                                    .fontWeight(.bold)
                            }
                            Spacer()
                        }
                        .foregroundStyle(waypoints.count >= 2 ? AppTheme.onAccent : AppTheme.textTertiary)
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(waypoints.count >= 2 ? AppTheme.accent : AppTheme.surfaceElevated)
                    .disabled(waypoints.count < 2 || isCalculating)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("Planear ruta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onAppear {
                autocomplete.region = appState.currentMapRegion ?? defaultUserRegion()
                guard !didSeedInitialStops else { return }
                didSeedInitialStops = true
                if waypoints.isEmpty, let loc = appState.locationService.currentLocation {
                    waypoints.append(
                        Waypoint(
                            name: "Mi ubicación",
                            subtitle: "Punto de salida",
                            point: GeoPoint(location: loc)
                        )
                    )
                }
                if let initialDestination {
                    waypoints.append(initialDestination)
                }
            }
        }
    }

    private func defaultUserRegion() -> MKCoordinateRegion? {
        guard let loc = appState.locationService.currentLocation else { return nil }
        return MKCoordinateRegion(
            center: loc.coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
        )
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

    private func selectSuggestion(_ suggestion: AddressSuggestion) {
        errorMessage = nil
        isResolvingSuggestion = true
        Task {
            defer { isResolvingSuggestion = false }
            do {
                if let waypoint = try await autocomplete.resolve(suggestion) {
                    waypoints.append(waypoint)
                    searchQuery = ""
                    fallbackResults = []
                    autocomplete.clear()
                } else {
                    errorMessage = "No se pudo obtener la ubicación exacta de \"\(suggestion.title)\"."
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func performManualSearch() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorMessage = nil
        isManualSearching = true
        let region = appState.currentMapRegion ?? defaultUserRegion()
        Task {
            defer { isManualSearching = false }
            do {
                let results = try await appState.routingService.searchPlaces(query: trimmed, region: region)
                fallbackResults = results
                if results.isEmpty && autocomplete.suggestions.isEmpty {
                    errorMessage = "No se encontraron coincidencias para \"\(trimmed)\"."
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
