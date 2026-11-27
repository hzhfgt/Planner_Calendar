import SwiftUI
import UIKit

private enum AppTab: Hashable {
    case planner
    case health
}

@main
struct PlannerApp: App {
    @State private var selectedTab: AppTab = .planner
    @State private var weekTodoRequest: UUID?
    @StateObject private var healthStore = HealthStore()

    init() {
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
                PlannerView(weekTodoRequest: weekTodoRequest)
                    .background(HealthTheme.bg.ignoresSafeArea())
                    .tabItem {
                        Label("规划", systemImage: "calendar")
                    }
                    .tag(AppTab.planner)

                HealthView(store: healthStore)
                    .tabItem {
                        Label("健康", systemImage: "heart")
                    }
                    .tag(AppTab.health)
            }
            .tint(HealthTheme.accent)
            .preferredColorScheme(.light)
            .onOpenURL { url in
                if url == PlannerLink.currentWeekTodos {
                    selectedTab = .planner
                    weekTodoRequest = UUID()
                }
            }
        }
    }
}

private struct PlannerView: UIViewControllerRepresentable {
    let weekTodoRequest: UUID?
    func makeUIViewController(context: Context) -> PlannerController { PlannerController() }
    func updateUIViewController(_ controller: PlannerController, context: Context) {
        controller.openWeekTodos(for: weekTodoRequest)
    }

    static func dismantleUIViewController(_ controller: PlannerController, coordinator: ()) {
        controller.disconnect()
    }
}
