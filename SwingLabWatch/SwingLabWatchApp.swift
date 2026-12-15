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
    @State private var pickingClub = false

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
                    // "End" would end the phone's session too, so this has a button of its own.
                    Text("Only works while the screen is on.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                    Button("Restart") { session.restart() }
                        .font(.footnote)
                }
                HStack(spacing: 6) {
                    // Change club from the wrist: the phone files the next swings under it.
                    Button(session.club ?? "Club") { pickingClub = true }
                    Button("End", role: .destructive) { session.endEverything() }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 6)
            .sheet(isPresented: $pickingClub) {
                List(WatchClubs.all, id: \.self) { club in
                    Button {
                        session.choose(club)
                        pickingClub = false
                    } label: {
                        HStack {
                            Text(club)
                            Spacer()
                            if club == session.club { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 10) {
                Text("SwingLab").font(.headline)
                if let last = session.lastSession {
                    Text("Session over. \(last)")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                }
                Button {
                    session.start()
                } label: {
                    Text("Start").font(.title3.bold()).frame(maxWidth: .infinity)
                }
                .tint(.green)
                if session.lastSession == nil {
                    Text("Start range mode on your iPhone too. Wear the watch on your lead wrist.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 6)
            // The phone ending the session must not leave the club list waiting to open next time.
            .onAppear { pickingClub = false }
        }
    }
}
