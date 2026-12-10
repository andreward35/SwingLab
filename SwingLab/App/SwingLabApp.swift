import SwiftUI
import SwiftData

@main
struct SwingLabApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: Swing.self)
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("Swings", systemImage: "figure.golf") }
            CompareView()
                .tabItem { Label("Compare", systemImage: "rectangle.split.2x1") }
            TrendsView()
                .tabItem { Label("Trends", systemImage: "chart.line.uptrend.xyaxis") }
        }
    }
}
