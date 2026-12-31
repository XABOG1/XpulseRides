import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct MapExploreView: View {
    @EnvironmentObject private var appState: AppState

    @State private var cameraRequest: OSMCameraRequest? = OSMCameraRequest(
        id: "initial-default",
        region: MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: AppConfig.defaultLatitude, longitude: AppConfig.defaultLongitude),
            span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
        ),
        animated: false
    )
    @State private var showPlanner = false
    @State private var plannerInitialDestination: Waypoint?
    @State private var selectedPOI: POICategory?
    @State private var poiResults: [POIItem] = []
    @State private var isLoadingPOIs = false
    @State private var hasCenteredOnUser = false
    @State private var pendingCenterOnUser = false
    @State private var tappedDestination: Waypoint?
    @State private var isResolvingDestination = false
    @State private var isCalculatingTappedRoute = false
    @State private var reverseGeocodeTask: Task<Void, Never>?

    private var displayedRoute: PlannedRoute? {
        appState.activeRoute ?? appState.draftPreviewRoute
    }

    var body: some View {
        ZStack {
            OSMMapView(
                style: appState.settings.mapStyle,
                isInteractive: true,
                showsUserLocation: true,
                showsControls: true,
                cameraRequest: cameraRequest,
                routePolyline: displayedRoute?.polyline ?? [],
                routeColor: UIColor(AppTheme.routeStroke),
                routeLineWidth: 5,
                trackPolyline: appState.isNavigating ? [] : appState.recorderService.recordedSamples,
                trackColor: UIColor(AppTheme.info),
                waypoints: displayedRoute?.waypoints ?? [],
                destinationPin: appState.isNavigating ? nil : tappedDestination,
                pois: poiResults,
                onRegionChange: { region in
                    appState.currentMapRegion = region
                },
                onMapTap: appState.isNavigating ? nil : { coordinate in
                    handleMapTap(at: coordinate)
                }
            )
            .ignoresSafeArea()
            .onReceive(appState.locationService.$currentLocation.compactMap { $0 }) { location in
                if !hasCenteredOnUser || pendingCenterOnUser {
                    hasCenteredOnUser = true
                    pendingCenterOnUser = false
                    moveCamera(to: location.coordinate, spanDelta: 0.015, animated: true)
                }
            }

            // Overlays kept cleanly inside safe areas while the OSM map fills 100% of the screen
            VStack(spacing: 10) {
                if appState.isNavigating {
                    ActiveNavigationOverlay()
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                } else {
                    topExploreBar
                        .padding(.horizontal, 12)
                        .padding(.top, 8)

                    poiFilterStrip
                }

                Spacer()

                HStack {
                    OSMAttributionBadge(style: appState.settings.mapStyle)
                    Spacer()
                }
                .padding(.horizontal, 14)

                if appState.isNavigating {
                    ActiveNavigationBottomBar()
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                } else if let tapped = tappedDestination {
                    tappedDestinationCard(tapped)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                } else if let preview = appState.draftPreviewRoute {
                    draftPreviewCard(preview)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                } else {
                    bottomControlsRow
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                }
            }
        }
        .sheet(isPresented: $showPlanner, onDismiss: {
            plannerInitialDestination = nil
        }) {
            RoutePlannerSheet(initialDestination: plannerInitialDestination) { calculatedRoute in
                tappedDestination = nil
                appState.draftPreviewRoute = calculatedRoute
                if let region = RoutePreviewMap.boundingRegion(for: calculatedRoute.polyline) {
                    cameraRequest = OSMCameraRequest(region: region, animated: true)
                }
            }
            .environmentObject(appState)
        }
    }

    private var topExploreBar: some View {
        HStack(spacing: 10) {
            DashboardStatusPill(
                state: appState.bluetoothService.connectionState,
                isRecording: appState.recorderService.isRecording
            ) {
                appState.selectedTab = .motorcycle
            }

            Spacer()

            Menu {
                ForEach(OSMMapStyle.allCases) { style in
                    Button {
                        appState.setMapStyle(style)
                    } label: {
                        Label(
                            style.displayName,
                            systemImage: appState.settings.mapStyle == style ? "checkmark" : style.systemImage
                        )
                    }
                }
            } label: {
                Image(systemName: appState.settings.mapStyle.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(AppTheme.surface.opacity(0.95)))
                    .overlay(Circle().stroke(AppTheme.border, lineWidth: 1))
            }
            .accessibilityLabel("Cambiar capa de OpenStreetMap")

            Button {
                appState.showAccountSheet = true
            } label: {
                Image(systemName: appState.session == nil ? "person.crop.circle" : "person.crop.circle.fill")
                    .font(.title3)
                    .foregroundStyle(appState.session == nil ? AppTheme.textPrimary : AppTheme.accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(AppTheme.surface.opacity(0.95)))
                    .overlay(Circle().stroke(AppTheme.border, lineWidth: 1))
            }
        }
    }

    private var poiFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(POICategory.allCases) { category in
                    let isSelected = selectedPOI == category
                    Button {
                        togglePOI(category)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: category.systemImage)
                                .font(.caption.weight(.semibold))
                            Text(category.label)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? AppTheme.onAccent : AppTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? AppTheme.accent : AppTheme.surface.opacity(0.94))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(isSelected ? Color.clear : AppTheme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if isLoadingPOIs {
                    ProgressView()
                        .tint(AppTheme.accent)
                        .padding(.horizontal, 8)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private var bottomControlsRow: some View {
        VStack(spacing: 10) {
            if appState.recorderService.isRecording && appState.recorderService.currentMode == .freeRide {
                HStack(spacing: 14) {
                    Circle()
                        .fill(AppTheme.danger)
                        .frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Grabando trayecto libre")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("\(RideFormatters.distance(meters: appState.recorderService.liveStats.distanceMeters)) · \(RideFormatters.stopwatch(seconds: appState.recorderService.liveStats.durationSeconds))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    Text(RideFormatters.speed(kmh: appState.locationService.currentSpeedKmh))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(AppTheme.accent)
                }
                .rideCardStyle(padding: 12)
            }

            HStack(spacing: 12) {
                Button {
                    plannerInitialDestination = nil
                    showPlanner = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                            .font(.headline)
                        Text("Planear ruta")
                            .font(.headline)
                        Spacer()
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .foregroundStyle(AppTheme.onAccent)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.accent)
                    )
                    .shadow(color: AppTheme.accent.opacity(0.28), radius: 10, y: 4)
                }
                .buttonStyle(.plain)

                Button {
                    centerOnUser()
                } label: {
                    Group {
                        if pendingCenterOnUser || (appState.locationService.isLocating && appState.locationService.currentLocation == nil) {
                            ProgressView()
                                .tint(AppTheme.accent)
                        } else {
                            Image(systemName: appState.locationService.isDeniedOrRestricted ? "location.slash.fill" : "location.fill")
                                .font(.title3)
                                .foregroundStyle(appState.locationService.isDeniedOrRestricted ? AppTheme.danger : AppTheme.textPrimary)
                        }
                    }
                    .frame(width: 52, height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.surface.opacity(0.96))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(AppTheme.border, lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Centrar en mi ubicación real")
            }
        }
    }

    private func tappedDestinationCard(_ destination: Waypoint) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(AppTheme.accentSoft)
                        .frame(width: 38, height: 38)
                    if isResolvingDestination {
                        ProgressView()
                            .tint(AppTheme.accent)
                    } else {
                        Image(systemName: "flag.checkered")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.accent)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(destination.name)
                        .font(.headline)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Text(destination.subtitle.isEmpty ? "Destino seleccionado en el mapa" : destination.subtitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    reverseGeocodeTask?.cancel()
                    tappedDestination = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.textTertiary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    plannerInitialDestination = destination
                    showPlanner = true
                } label: {
                    Label("Con paradas", systemImage: "plus.circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AppTheme.surfaceElevated)
                        .foregroundStyle(AppTheme.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(isCalculatingTappedRoute)

                Button {
                    routeToTappedDestination(destination)
                } label: {
                    HStack(spacing: 6) {
                        if isCalculatingTappedRoute {
                            ProgressView()
                                .tint(AppTheme.onAccent)
                            Text("Calculando...")
                        } else {
                            Image(systemName: "location.north.fill")
                            Text("Fijar destino")
                        }
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AppTheme.accent)
                    .foregroundStyle(AppTheme.onAccent)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(isCalculatingTappedRoute)
            }
        }
        .rideCardStyle(padding: 14)
    }

    private func draftPreviewCard(_ route: PlannedRoute) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(route.name)
                        .font(.headline)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Text("\(RideFormatters.distance(meters: route.totalDistanceMeters)) · \(RideFormatters.duration(seconds: route.expectedDurationSeconds)) · \(route.waypoints.count) puntos")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                Button {
                    appState.draftPreviewRoute = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.textTertiary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    appState.saveRoute(route)
                } label: {
                    Label("Guardar", systemImage: "bookmark.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AppTheme.surfaceElevated)
                        .foregroundStyle(AppTheme.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    appState.saveRoute(route)
                    _ = appState.startNavigation(route: route)
                } label: {
                    Label("Iniciar ruta", systemImage: "location.north.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AppTheme.accent)
                        .foregroundStyle(AppTheme.onAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .rideCardStyle(padding: 14)
    }

    private func handleMapTap(at coordinate: CLLocationCoordinate2D) {
        reverseGeocodeTask?.cancel()
        let placeholder = Waypoint(
            name: "Punto seleccionado",
            subtitle: String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude),
            point: GeoPoint(coordinate: coordinate)
        )
        tappedDestination = placeholder
        isResolvingDestination = true

        let targetId = placeholder.id
        reverseGeocodeTask = Task {
            let resolved = await appState.routingService.reverseGeocode(coordinate: coordinate)
            guard !Task.isCancelled, tappedDestination?.id == targetId else { return }
            tappedDestination = Waypoint(
                id: targetId,
                name: resolved.name,
                subtitle: resolved.subtitle,
                point: resolved.point
            )
            isResolvingDestination = false
        }
    }

    private func routeToTappedDestination(_ destination: Waypoint) {
        guard let userLocation = appState.locationService.currentLocation else {
            appState.locationService.refreshLocation()
            appState.showToast("Esperando tu ubicación GPS para trazar la ruta")
            return
        }

        let origin = Waypoint(
            name: "Mi ubicación",
            subtitle: "Punto de salida",
            point: GeoPoint(location: userLocation)
        )
        isCalculatingTappedRoute = true
        Task {
            defer { isCalculatingTappedRoute = false }
            do {
                let route = try await appState.routingService.calculateRoute(
                    name: "",
                    waypoints: [origin, destination]
                )
                tappedDestination = nil
                appState.draftPreviewRoute = route
                if let region = RoutePreviewMap.boundingRegion(for: route.polyline) {
                    cameraRequest = OSMCameraRequest(region: region, animated: true)
                }
            } catch {
                appState.showToast(error.localizedDescription)
            }
        }
    }

    private func centerOnUser() {
        let locationService = appState.locationService

        if locationService.isDeniedOrRestricted {
            pendingCenterOnUser = false
            appState.alert = AppAlert(
                title: "Ubicación desactivada",
                message: "Para centrar el mapa en tu ubicación real, permite el acceso a Ubicación en Ajustes del iPhone.",
                actionTitle: "Abrir Ajustes",
                actionKind: .openSettings
            )
            return
        }

        if let location = locationService.currentLocation {
            pendingCenterOnUser = false
            hasCenteredOnUser = true
            moveCamera(to: location.coordinate, spanDelta: 0.015, animated: true)
            locationService.refreshLocation()
            if locationService.accuracyAuthorization == .reducedAccuracy {
                appState.showToast("Ubicación aproximada activa. Activa Precisión en Ajustes.")
            }
        } else {
            pendingCenterOnUser = true
            locationService.refreshLocation()
            appState.showToast("Buscando tu ubicación GPS real...")
        }
    }

    private func moveCamera(to coordinate: CLLocationCoordinate2D, spanDelta: CLLocationDegrees, animated: Bool) {
        cameraRequest = OSMCameraRequest(
            region: MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
            ),
            animated: animated
        )
    }

    private func togglePOI(_ category: POICategory) {
        if selectedPOI == category {
            selectedPOI = nil
            poiResults = []
            return
        }
        selectedPOI = category
        let center = appState.locationService.currentLocation?.coordinate
            ?? appState.currentMapRegion?.center
            ?? CLLocationCoordinate2D(latitude: AppConfig.defaultLatitude, longitude: AppConfig.defaultLongitude)
        isLoadingPOIs = true
        Task {
            defer { isLoadingPOIs = false }
            do {
                let items = try await appState.routingService.searchPOIs(category: category, around: center)
                poiResults = items
                if items.isEmpty {
                    appState.showToast("No se encontraron resultados cercanos")
                }
            } catch {
                appState.showToast("Error buscando lugares cercanos")
            }
        }
    }
}
