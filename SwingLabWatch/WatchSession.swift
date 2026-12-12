import Foundation
import CoreMotion
import HealthKit
import WatchConnectivity
import WatchKit
import Observation

/// Runs a range session on the watch: keeps the app awake, reads the wrist sensors,
/// sends each swing to the phone and shows the phone's verdict with a tap on the wrist.
@Observable
final class WatchSession: NSObject, WCSessionDelegate, @unchecked Sendable {
    // Shown on screen; only changed on the main thread.
    var running = false
    var swings = 0
    var wristTempo: Double?
    var headline = "Ready"
    var value = ""
    var severity = "none"           // "good", "watch", "fault" or "none"
    var phoneReachable = false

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
                session.startActivity(with: Date())
                DispatchQueue.main.async { self.workout = session }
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

    func stop() {
        motion.stopDeviceMotionUpdates()
        workout?.end()
        workout = nil
        running = false
        headline = "Ready"
        value = ""
        severity = "none"
    }

    private func report(_ swing: WristSwing) {
        let message: [String: Any] = [
            "kind": "wristSwing",
            "tempo": swing.tempo,
            "backswing": swing.backswing,
            "downswing": swing.downswing,
            "peakRate": swing.peakRate
        ]
        if WCSession.default.activationState == .activated {
            if WCSession.default.isReachable {
                WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
            } else {
                WCSession.default.transferUserInfo(message)
            }
        }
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

    private func handle(_ message: [String: Any]) {
        guard message["kind"] as? String == "verdict" else { return }
        let headline = message["headline"] as? String ?? ""
        let value = message["value"] as? String ?? ""
        let severity = message["severity"] as? String ?? "none"
        DispatchQueue.main.async {
            self.headline = headline
            self.value = value
            self.severity = severity
            // One tap for good, a double buzz when something needs attention.
            WKInterfaceDevice.current().play(severity == "good" ? .success : .failure)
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
        handle(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }
}
