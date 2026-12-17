import Foundation
import CoreMotion
import HealthKit
import WatchConnectivity
import WatchKit
import Observation

/// Runs a range session on the watch: keeps the app awake, reads the wrist sensors,
/// sends each swing to the phone and shows the phone's verdict with a tap on the wrist.
@Observable
final class WatchSession: NSObject, WCSessionDelegate, HKWorkoutSessionDelegate, @unchecked Sendable {
    // Shown on screen; only changed on the main thread.
    var running = false
    var swings = 0
    var wristTempo: Double?
    var headline = "Ready"
    var value = ""
    var severity = "none"           // "good", "watch", "fault" or "none"
    var phoneReachable = false
    /// The club the phone is filing swings under, once the phone has said or the wrist has chosen.
    var club: String?
    /// Shown after the phone's session ends, until the next one starts.
    var lastSession: String?
    /// False when the workout that keeps the app running with the wrist down isn't running:
    /// swings are then only felt while the screen is on.
    var keepsRunning = true

    @ObservationIgnored private var workout: HKWorkoutSession?
    private let health = HKHealthStore()
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private let detector = WristSwingDetector()

    override init() {
        super.init()
        motionQueue.maxConcurrentOperationCount = 1
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func start() {
        guard !running else { return }
        running = true
        keepsRunning = true
        lastSession = nil
        swings = 0
        headline = "Watching"
        value = ""
        severity = "none"

        // A workout session is what lets a watch app keep running with your wrist down.
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        health.requestAuthorization(toShare: share, read: []) { [weak self] _, _ in
            guard let self else { return }
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .golf
            configuration.locationType = .outdoor
            if let session = try? HKWorkoutSession(healthStore: self.health, configuration: configuration) {
                session.delegate = self
                DispatchQueue.main.async {
                    // "End" may have been pressed while the permission question was up.
                    guard self.running else { return }
                    self.workout = session
                    session.startActivity(with: Date())
                    self.tellPhone("workoutStarted")
                }
            } else {
                DispatchQueue.main.async { self.workoutLost("workoutFailed") }
            }
        }

        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 100.0
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] data, _ in
            guard let self, let d = data else { return }
            let r = d.rotationRate
            let rate = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
            if let swing = self.detector.add(time: d.timestamp, rate: rate) {
                self.report(swing)
            }
        }
    }

    /// "End" on the wrist ends the phone's range session too: it shows its summary and, unless
    /// its voice is off, says it, so nobody has to walk to the phone.
    func endEverything() {
        send(["kind": "endSession"])
        stop()
    }

    /// Changes the club the phone files the next swings under.
    func choose(_ club: String) {
        self.club = club
        send(["kind": "club", "club": club])
        DispatchQueue.main.async { WKInterfaceDevice.current().play(.click) }
    }

    /// Starts feeling for swings again after the watch stopped the workout, without ending the
    /// phone's session or losing the count.
    func restart() {
        let felt = swings
        stop()
        start()
        swings = felt
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        workout?.end()
        workout = nil
        running = false
        headline = "Ready"
        value = ""
        severity = "none"
    }

    // MARK: The workout that keeps the watch app running

    /// Another workout starting (Apple's Workout app, a golf GPS app) ends this one, and it can
    /// fail to start at all. Either way the screen has to say so, or it would go on showing
    /// "Watching" while feeling nothing once the screen sleeps.
    private func workoutLost(_ event: String) {
        guard running else { return }
        workout = nil
        keepsRunning = false
        tellPhone(event)
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        DispatchQueue.main.async {
            // Our own "End" clears `workout` first, so this is only true when the watch ended it.
            guard self.workout === workoutSession else { return }
            self.workoutLost("workoutEnded")
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            guard self.workout === workoutSession else { return }
            self.workoutLost("workoutFailed")
        }
    }

    private func send(_ message: [String: Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        var message = message
        message["sent"] = Date().timeIntervalSince1970
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
        } else {
            // Held until the phone can be reached; the phone ignores it if that takes too long.
            WCSession.default.transferUserInfo(message)
        }
    }

    /// One fixed word about the workout, for the phone's Diagnostics record.
    private func tellPhone(_ event: String) {
        send(["kind": "watchStatus", "event": event])
    }

    private func report(_ swing: WristSwing) {
        send([
            "kind": "wristSwing",
            "tempo": swing.tempo,
            "backswing": swing.backswing,
            "downswing": swing.downswing,
            "peakRate": swing.peakRate
        ])
        DispatchQueue.main.async {
            self.swings += 1
            self.wristTempo = swing.tempo
            self.headline = "Swing felt"
            self.value = "measuring…"
            self.severity = "none"
            WKInterfaceDevice.current().play(.click)
        }
    }

    // MARK: Messages from the phone

    /// `queued` messages were held until the watch app could be reached. Without the checks
    /// below, opening the watch app after a session would replay every verdict it missed.
    private func handle(_ message: [String: Any], queued: Bool) {
        if queued {
            guard let sent = message["sent"] as? Double,
                  abs(Date().timeIntervalSince1970 - sent) < 30 else { return }
        }
        let kind = message["kind"] as? String
        if kind == "club" {
            // Only a club from the watch's own list is shown.
            guard let club = message["club"] as? String, WatchClubs.all.contains(club) else { return }
            DispatchQueue.main.async { self.club = club }
            return
        }
        if kind == "ended" {
            // The phone's session is over (ended there, from here, or by itself after a long
            // absence): stop feeling for swings so the watch isn't left running a workout.
            let headline = message["headline"] as? String ?? ""
            let swings = message["swings"] as? Int ?? 0
            DispatchQueue.main.async {
                if self.running {
                    self.stop()
                    WKInterfaceDevice.current().play(.stop)
                }
                let count = "\(swings) swing\(swings == 1 ? "" : "s")"
                self.lastSession = headline.isEmpty ? count : "\(count). \(headline)"
            }
            return
        }
        guard kind == "verdict" else { return }
        let headline = message["headline"] as? String ?? ""
        let value = message["value"] as? String ?? ""
        let severity = message["severity"] as? String ?? "none"
        DispatchQueue.main.async {
            guard self.running else { return }
            self.headline = headline
            self.value = value
            self.severity = severity
            // One tap for good, a double buzz when something needs attention, and a plain
            // click for a result that is neither (a swing saved without a verdict).
            let buzz: WKHapticType = severity == "good" ? .success : (severity == "none" ? .click : .failure)
            WKInterfaceDevice.current().play(buzz)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let reachable = session.isReachable
        DispatchQueue.main.async { self.phoneReachable = reachable }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        DispatchQueue.main.async { self.phoneReachable = reachable }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message, queued: false)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo, queued: true)
    }
}
