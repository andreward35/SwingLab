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
    // "system", "dark" or "light". Chosen under Appearance on the Swings tab.
    @AppStorage("appTheme") private var theme = "system"

    private var scheme: ColorScheme? {
        switch theme {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    /// Lime on black for the dark theme, deep green on white for the light one.
    private var accent: Color? {
        switch theme {
        case "dark": return Color(red: 0.78, green: 0.96, blue: 0.20)
        case "light": return Color(red: 0.09, green: 0.40, blue: 0.23)
        default: return nil
        }
    }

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
        .preferredColorScheme(scheme)
        .tint(accent)
        .task {
            PhoneWatchLink.shared.activate()
            await AccessStore.shared.checkDateOnline()
            if UserDefaults.standard.bool(forKey: "demoSwings") {
                DemoData.seedIfEmpty(context)
            }
        }
    }
}
