import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $appState.selectedTab) {
                MapExploreView()
                    .tabItem {
                        Label("Mapa", systemImage: "map.fill")
                    }
                    .tag(AppTab.map)

                SavedRoutesView()
                    .tabItem {
                        Label("Rutas", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    }
                    .tag(AppTab.routes)

                TripHistoryView()
                    .tabItem {
                        Label("Historial", systemImage: "clock.arrow.circlepath")
                    }
                    .tag(AppTab.history)

                MotorcycleView()
                    .tabItem {
                        Label("Moto", systemImage: "gauge.with.dots.needle.67percent")
                    }
                    .tag(AppTab.motorcycle)
            }

            if let toast = appState.toastMessage {
                ToastBanner(message: toast)
                    .padding(.top, 12)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appState.toastMessage)
        .sheet(isPresented: $appState.showAccountSheet) {
            AccountSheet()
                .environmentObject(appState)
        }
        .alert("Aviso", isPresented: Binding(
            get: { appState.alertMessage != nil },
            set: { if !$0 { appState.alertMessage = nil } }
        )) {
            Button("Ir a Moto") {
                appState.alertMessage = nil
                appState.selectedTab = .motorcycle
            }
            Button("Entendido", role: .cancel) {
                appState.alertMessage = nil
            }
        } message: {
            Text(appState.alertMessage ?? "")
        }
    }
}
