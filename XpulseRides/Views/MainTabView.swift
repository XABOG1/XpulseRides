import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        appearance.backgroundColor = UIColor(AppTheme.background.opacity(0.88))
        appearance.stackedLayoutAppearance.selected.iconColor = UIColor(AppTheme.accent)
        appearance.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: UIColor(AppTheme.accent)]
        appearance.stackedLayoutAppearance.normal.iconColor = UIColor(AppTheme.textTertiary)
        appearance.stackedLayoutAppearance.normal.titleTextAttributes = [.foregroundColor: UIColor(AppTheme.textTertiary)]
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithDefaultBackground()
        navAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        navAppearance.backgroundColor = UIColor(AppTheme.background.opacity(0.90))
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor(AppTheme.textPrimary)]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor(AppTheme.textPrimary)]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.background
                .ignoresSafeArea()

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
                    .allowsHitTesting(false)
                    .zIndex(100)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appState.toastMessage)
        .sheet(isPresented: $appState.showAccountSheet) {
            AccountSheet()
                .environmentObject(appState)
        }
        .alert(
            appState.alert?.title ?? "Aviso",
            isPresented: Binding(
                get: { appState.alert != nil },
                set: { if !$0 { appState.alert = nil } }
            ),
            presenting: appState.alert
        ) { currentAlert in
            if let actionTitle = currentAlert.actionTitle, let actionKind = currentAlert.actionKind {
                Button(actionTitle) {
                    handleAlertAction(actionKind)
                }
            }
            Button("Entendido", role: .cancel) {
                appState.alert = nil
            }
        } message: { currentAlert in
            Text(currentAlert.message)
        }
    }

    private func handleAlertAction(_ kind: AppAlert.ActionKind) {
        switch kind {
        case .openMotorcycleTab:
            appState.selectedTab = .motorcycle
        case .openSettings:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
}
