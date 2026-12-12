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

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func sendVerdict(headline: String, value: String, severity: Severity?) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let message: [String: Any] = [
            "kind": "verdict",
            "headline": headline,
            "value": value,
            "severity": severity?.rawValue ?? "none"
        ]
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
        } else {
            WCSession.default.transferUserInfo(message)
        }
    }

    private func handle(_ message: [String: Any]) {
        guard message["kind"] as? String == "wristSwing", let tempo = message["tempo"] as? Double else { return }
        let reading = WristReading(tempo: tempo,
                                   backswing: message["backswing"] as? Double ?? 0,
                                   downswing: message["downswing"] as? Double ?? 0,
                                   peakRate: message["peakRate"] as? Double ?? 0,
                                   received: Date())
        DispatchQueue.main.async { self.lastWrist = reading }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let paired = session.isPaired
        DispatchQueue.main.async { self.watchPaired = paired }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }
}
