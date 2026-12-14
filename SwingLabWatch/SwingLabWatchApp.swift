import SwiftUI

@main
struct SwingLabWatchApp: App {
    @State private var session = WatchSession()

    var body: some Scene {
        WindowGroup {
            WatchHomeView(session: session)
        }
    }
}

struct WatchHomeView: View {
    let session: WatchSession

    private var tint: Color {
        switch session.severity {
        case "good": return .green
        case "watch": return .orange
        case "fault": return .red
        default: return .white
        }
    }

    var body: some View {
        if session.running {
            VStack(spacing: 6) {
                Text(session.headline)
                    .font(.title3.bold())
                    .foregroundStyle(tint)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                if !session.value.isEmpty {
                    Text(session.value)
                        .font(.title2.bold().monospacedDigit())
                }
                if let tempo = session.wristTempo {
                    Text(String(format: "Wrist tempo %.1f : 1", tempo))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text("\(session.swings) swings")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if !session.keepsRunning {
                    Text("Only works while the screen is on. End and start again.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
                Button("End", role: .destructive) { session.stop() }
                    .padding(.top, 4)
            }
            .padding(.horizontal, 6)
        } else {
            VStack(spacing: 10) {
                Text("SwingLab").font(.headline)
                Button {
                    session.start()
                } label: {
                    Text("Start").font(.title3.bold()).frame(maxWidth: .infinity)
                }
                .tint(.green)
                Text("Start range mode on your iPhone too. Wear the watch on your lead wrist.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 6)
        }
    }
}
