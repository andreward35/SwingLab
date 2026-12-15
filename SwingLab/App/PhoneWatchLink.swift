import Foundation
import WatchConnectivity
import Observation

/// The phone's side of the Apple Watch connection: receives what the wrist felt,
/// and sends each swing's verdict back so the watch can show it and tap your wrist.
@Observable
final class PhoneWatchLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = PhoneWatchLink()

    struct WristReading {
        var tempo: Double
        var backswing: Double
        var downswing: Double
        var peakRate: Double
        var received: Date
    }

    // Only changed on the main thread.
    var lastWrist: WristReading?
    var watchPaired = false
    /// What the wrist asked for. Range mode watches these two counts go up.
    var clubChanges = 0
    var endRequests = 0

    @ObservationIgnored private var activated = false

    /// A message that waited in the queue longer than this is about a swing long gone.
    static let freshFor = 30.0

    func activate() {
        guard WCSession.isSupported(), !activated else { return }
        activated = true
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func sendVerdict(headline: String, value: String, severity: Severity?) {
        send(["kind": "verdict", "headline": headline, "value": value, "severity": severity?.rawValue ?? "none"])
    }

    /// The club range mode is filing swings under, so the watch shows the same one.
    func sendClub(_ club: String) {
        // Only worth saying to a watch that is listening now.
        send(["kind": "club", "club": club], liveOnly: true)
    }

    /// The phone's session is over, however it ended: the watch stops too and shows the headline.
    func sendEnded(headline: String, swings: Int) {
        send(["kind": "ended", "headline": headline, "swings": swings])
    }

    private func send(_ fields: [String: Any], liveOnly: Bool = false) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        var message = fields
        message["sent"] = Date().timeIntervalSince1970
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
        } else if !liveOnly {
            WCSession.default.transferUserInfo(message)
        }
    }

    /// `queued` messages were held until the phone could be reached, which can be hours later:
    /// they are dropped once stale, so an old swing is never shown or recorded as if it were new.
    private func handle(_ message: [String: Any], queued: Bool) {
        if queued {
            guard let sent = message["sent"] as? Double,
                  abs(Date().timeIntervalSince1970 - sent) < Self.freshFor else { return }
        }
        if message["kind"] as? String == "watchStatus" {
            // Only these fixed words are recorded, never free text.
            let known = ["workoutStarted": "workout running, so it keeps going with the wrist down",
                         "workoutFailed": "workout could not start, so it only works with the screen on",
                         "workoutEnded": "workout was ended by the watch, so it only works with the screen on"]
            if let event = message["event"] as? String, let meaning = known[event] {
                Diagnostics.note("Watch: \(meaning)")
                if event == "workoutStarted" {
                    // The watch has just started: tell it which club the phone is on.
                    sendClub(UserDefaults.standard.string(forKey: "defaultClub") ?? "7 Iron")
                }
            }
            return
        }
        if message["kind"] as? String == "club" {
            // Only a club from the app's own list is taken, never free text.
            guard let club = message["club"] as? String, Clubs.all.contains(club) else { return }
            Diagnostics.note("Watch: club changed from the wrist")
            DispatchQueue.main.async {
                UserDefaults.standard.set(club, forKey: "defaultClub")
                self.clubChanges += 1
            }
            return
        }
        if message["kind"] as? String == "endSession" {
            Diagnostics.note("Watch: asked to end the session")
            DispatchQueue.main.async { self.endRequests += 1 }
            return
        }
        guard message["kind"] as? String == "wristSwing", let tempo = message["tempo"] as? Double else { return }
        let reading = WristReading(tempo: tempo,
                                   backswing: message["backswing"] as? Double ?? 0,
                                   downswing: message["downswing"] as? Double ?? 0,
                                   peakRate: message["peakRate"] as? Double ?? 0,
                                   received: Date())
        Diagnostics.note(String(format: "Watch felt a swing: tempo %.1f", tempo))
        DispatchQueue.main.async { self.lastWrist = reading }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let paired = session.isPaired
        let problem = error?.localizedDescription ?? "none"
        Diagnostics.note("Watch link: state \(activationState.rawValue), paired \(paired), error \(problem)")
        DispatchQueue.main.async { self.watchPaired = paired }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message, queued: false)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo, queued: true)
    }
}
