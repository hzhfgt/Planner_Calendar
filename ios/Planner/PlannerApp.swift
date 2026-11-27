import SwiftUI

@main
struct PlannerApp: App {
    @State private var weekTodoRequest: UUID?
    var body: some Scene {
        WindowGroup {
            PlannerView(weekTodoRequest: weekTodoRequest)
                .preferredColorScheme(.light)
                .onOpenURL { url in
                    if url == PlannerLink.currentWeekTodos { weekTodoRequest = UUID() }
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
