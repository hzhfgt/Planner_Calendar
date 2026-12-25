import SwiftUI
import UIKit

private enum AppTab: Hashable {
    case planner
    case health
}

@main
struct PlannerApp: App {
    @State private var selectedTab: AppTab = .planner
    @StateObject private var plannerStore: PlannerStore
    @StateObject private var healthStore: HealthStore
    @StateObject private var backupCoordinator: AppBackupCoordinator

    init() {
        let planner = PlannerStore()
        let health = HealthStore()
        _plannerStore = StateObject(wrappedValue: planner)
        _healthStore = StateObject(wrappedValue: health)
        _backupCoordinator = StateObject(wrappedValue: AppBackupCoordinator(plannerStore: planner, healthStore: health))

        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 246 / 255, green: 246 / 255, blue: 244 / 255, alpha: 0.96)
        appearance.shadowColor = UIColor(red: 20 / 255, green: 24 / 255, blue: 22 / 255, alpha: 0.09)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedTab) {
                PlannerHomeView(store: plannerStore, backupCoordinator: backupCoordinator)
                    .tabItem {
                        Label("规划", systemImage: "calendar")
                    }
                    .tag(AppTab.planner)

                HealthView(store: healthStore, backupCoordinator: backupCoordinator)
                    .tabItem {
                        Label("健康", systemImage: "heart")
                    }
                    .tag(AppTab.health)
            }
            .tint(HealthTheme.accent)
            .preferredColorScheme(.light)
            // Refresh even when Health is not mounted. Transient interruptions
            // (for example a permission prompt) are not a new app session.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                healthStore.jumpToToday()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                if UIApplication.shared.applicationState == .active {
                    healthStore.jumpToToday()
                }
            }
            .onOpenURL { url in
                if url == PlannerLink.currentWeekTodos {
                    selectedTab = .planner
                    plannerStore.openCurrentWeekTodos()
                }
            }
        }
    }
}
