import SwiftUI
import SwiftData

@main
struct SwingLabApp: App {
    init() {
        // Switched on at launch, not when the first screen appears: the watch can start the
        // phone app in the background to hand over a message, and nothing is on screen then.
        PhoneWatchLink.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            // The saved swings are opened here, not at launch, so a launch while the phone is
            // locked doesn't touch them.
            StoreGate()
        }
    }
}

/// Tidying done once each time the app opens, when nothing can be in use yet.
@MainActor
enum Housekeeping {
    private static var done = false

    static func runOnce() {
        guard !done else { return }
        done = true
        let removed = VideoStore.clearTemporaryFiles()
        if removed > 0 { Diagnostics.note("Start-up: removed \(removed) left-over temporary files") }
        Task { await SoundRemover.retryWaiting() }
    }

    private static var removedOld = false

    /// For golfers who chose not to keep swing videos for ever (Settings, "Keep swing videos"):
    /// drops the video of swings older than that, once each time the app opens. The swings and
    /// everything measured stay. Does nothing unless that choice was made.
    static func removeOldVideos(_ context: ModelContext) {
        guard !removedOld else { return }
        removedOld = true
        let keepDays = UserDefaults.standard.integer(forKey: "keepVideoDays")
        guard keepDays > 0 else { return }
        let swings = (try? context.fetch(FetchDescriptor<Swing>())) ?? []
        // The phone's clock can be wrong, and a removed video is gone for good: nothing is
        // removed the first day it looks old enough, only on a later day if it still does.
        let key = "videosFirstSeenDue"
        let waiting = VideoStore.due(swings, keepDays: keepDays).count
        let choice = VideoKeeping.decide(anyDue: waiting > 0, firstSeenDue: UserDefaults.standard.string(forKey: key),
                                         today: VideoKeeping.dayKey(Date()))
        UserDefaults.standard.set(choice.remember, forKey: key)
        guard choice.remove else {
            if waiting > 0 { Diagnostics.note("Start-up: \(waiting) old videos are due to be removed, not before tomorrow") }
            return
        }
        let removed = VideoStore.removeOld(from: swings, keepDays: keepDays)
        if removed > 0 {
            try? context.save()
            Diagnostics.note("Start-up: removed the video of \(removed) swings older than \(keepDays) days")
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    // Launch arguments used by the automated screenshot run: -startTab N, -demoSwings YES.
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")
    // "dark", "light" or "system". Chosen in Settings on the Swings tab. Dark is the app's own look.
    @AppStorage("appTheme") private var theme = "dark"

    private var scheme: ColorScheme? {
        switch theme {
        case "dark": return .dark
        case "light": return .light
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
        .tint(Theme.accent)
        .task {
            PhoneWatchLink.shared.activate()
            Housekeeping.runOnce()
            // Before anything that waits: no swing can be open on screen yet.
            Housekeeping.removeOldVideos(context)
            await AccessStore.shared.checkDateOnline()
            if UserDefaults.standard.bool(forKey: "demoSwings") {
                DemoData.seedIfEmpty(context)
            }
        }
        // The phone keeps the app in memory for days, so the check at start-up can be a month
        // old. Coming back to the app in what the phone says is a new month asks again; at any
        // other time nothing is sent.
        .onChange(of: phase) { _, now in
            guard now == .active, AccessStore.shared.awaitingOnlineCheck else { return }
            Task { await AccessStore.shared.checkDateOnline() }
        }
    }
}
