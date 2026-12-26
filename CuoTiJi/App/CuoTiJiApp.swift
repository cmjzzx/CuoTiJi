import SwiftUI
import SwiftData

@main
struct CuoTiJiApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
        }
        .modelContainer(for: [Mistake.self, CategoryEdit.self])
    }
}
