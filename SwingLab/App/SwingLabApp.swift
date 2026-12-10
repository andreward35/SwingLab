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
    @Environment(\.modelContext) private var context
    // Launch arguments used by the automated screenshot run: -startTab N, -demoSwings YES.
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")

    var body: some View {
        TabView(selection: $tab) {
            LibraryView()
                .tabItem { Label("Swings", systemImage: "figure.golf") }
                .tag(0)
            CompareView()
                .tabItem { Label("Compare", systemImage: "rectangle.split.2x1") }
                .tag(1)
            TrendsView()
                .tabItem { Label("Trends", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(2)
        }
        .task {
            if UserDefaults.standard.bool(forKey: "demoSwings") {
                DemoData.seedIfEmpty(context)
            }
        }
    }
}
