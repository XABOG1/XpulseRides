import CoreLocation
import MapKit
import SwiftUI

struct MapExploreView: View {
    @EnvironmentObject private var appState: AppState

    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: AppConfig.defaultLatitude, longitude: AppConfig.defaultLongitude),
            span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
        )
    )
    @State private var showPlanner = false
    @State private var selectedPOI: POICategory?
    @State private var poiResults: [POIItem] = []
    @State private var isLoadingPOIs = false
    @State private var hasCenteredOnUser = false

    private var displayedRoute: PlannedRoute? {
        appState.activeRoute ?? appState.draftPreviewRoute
    }

    var body: some View {
        ZStack {
            Map(position: $cameraPosition) {
                UserAnnotation()

                if let route = displayedRoute {
                    if route.polyline.count > 1 {
                        MapPolyline(coordinates: route.polyline.map(\.coordinate))
                            .stroke(AppTheme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }

                    ForEach(Array(route.waypoints.enumerated()), id: \.element.id) { index, stop in
                        let tint: Color = index == 0 ? AppTheme.success : (index == route.waypoints.count - 1 ? AppTheme.accent : AppTheme.info)
                        Marker(stop.name, coordinate: stop.coordinate)
                            .tint(tint)
                    }
                }

                // Live free-ride or guided breadcrumb trail
                if appState.recorderService.recordedSamples.count > 1 && !appState.isNavigating {
                    MapPolyline(coordinates: appState.recorderService.recordedSamples.map(\.coordinate))
                        .stroke(AppTheme.info, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }

                // Nearby POI search markers
                ForEach(poiResults) { item in
                    Marker(item.name, systemImage: item.category.systemImage, coordinate: item.point.coordinate)
                        .tint(color(for: item.category))
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .ignoresSafeArea(edges: .top)
            .onReceive(appState.locationService.$currentLocation.compactMap { $0 }) { location in
                if !hasCenteredOnUser {
                    hasCenteredOnUser = true
                    cameraPosition = .region(
                        MKCoordinateRegion(
                            center: location.coordinate,
                            span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
                        )
                    )
                }
            }

            // Overlays
            VStack(spacing: 12) {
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

                if appState.isNavigating {
                    ActiveNavigationBottomBar()
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                } else if let preview = appState.draftPreviewRoute {
                    draftPreviewCard(preview)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                } else {
                    bottomControlsRow
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                }
            }
        }
        .sheet(isPresented: $showPlanner) {
            RoutePlannerSheet { calculatedRoute in
                appState.draftPreviewRoute = calculatedRoute
                if let region = RoutePreviewMap.boundingRegion(for: calculatedRoute.polyline) {
                    withAnimation {
                        cameraPosition = .region(region)
                    }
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
                        .foregroundStyle(isSelected ? .white : AppTheme.textPrimary)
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
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.accent)
                    )
                    .shadow(color: AppTheme.accent.opacity(0.35), radius: 10, y: 4)
                }
                .buttonStyle(.plain)

                Button {
                    centerOnUser()
                } label: {
                    Image(systemName: "location.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.textPrimary)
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
                .accessibilityLabel("Centrar en mi ubicación")
            }
        }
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
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .rideCardStyle(padding: 14)
    }

    private func centerOnUser() {
        let coord = appState.locationService.currentLocation?.coordinate
            ?? CLLocationCoordinate2D(latitude: AppConfig.defaultLatitude, longitude: AppConfig.defaultLongitude)
        withAnimation {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
                )
            )
        }
    }

    private func togglePOI(_ category: POICategory) {
        if selectedPOI == category {
            selectedPOI = nil
            poiResults = []
            return
        }
        selectedPOI = category
        let center = appState.locationService.currentLocation?.coordinate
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

    private func color(for category: POICategory) -> Color {
        switch category {
        case .fuel: return AppTheme.accent
        case .food: return AppTheme.warning
        case .atm: return AppTheme.success
        case .pharmacy: return AppTheme.info
        }
    }
}
