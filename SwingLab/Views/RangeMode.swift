import SwiftUI
import SwiftData
import AVFoundation
import Vision
import AudioToolbox
import CoreMotion

/// Hands-free capture: the camera records continuously, watches for a full swing,
/// and hands back a short clip of just that swing.
///
/// How it works: a movie file is always recording. A low-rate body-pose check on the live
/// frames looks for hands low (address) -> hands up near the shoulders (backswing) -> hands
/// quickly back down (downswing). About a second after that, the recording is stopped and
/// trimmed to the last few seconds. Idle footage is thrown away every 20 seconds.
@Observable
final class RangeSession: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
                          AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {

    // UI state — only touched on the main thread.
    var status = "Starting camera…"
    var errorMessage: String?
    var activeFPS = 0
    var bodyVisible = false
    /// The golfer's joints in the newest camera frame, for drawing body lines over the live picture.
    var liveFrame: PoseFrame?
    /// Width / height of the upright camera picture.
    var videoAspect = 9.0 / 16.0
    /// Setup checks shown before and between swings.
    var lightOK = true
    var steady = true
    /// How far the phone leans, in degrees (see `SetupGuide.lean`).
    var leanSide = 0.0
    var leanBack = 0.0
    var micOn = false

    let session = AVCaptureSession()
    @ObservationIgnored var onClip: ((URL) -> Void)?

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "swinglab.range")
    private let movieOutput = AVCaptureMovieFileOutput()
    private let dataOutput = AVCaptureVideoDataOutput()
    private let poseRequest = VNDetectHumanBodyPoseRequest()

    private enum Phase {
        case waiting                                    // haven't seen an address position yet
        case ready                                      // hands low: could start a swing
        case up(firstHigh: Double, lastHigh: Double)    // hands near shoulder height
        case hit(firstHigh: Double, impact: Double)     // hands came down fast: that was a swing
    }

    @ObservationIgnored private var phase: Phase = .waiting
    @ObservationIgnored private var configured = false
    @ObservationIgnored private var running = false
    @ObservationIgnored private var stopping = false
    @ObservationIgnored private var discard = false
    @ObservationIgnored private var pendingSpan: Double?
    @ObservationIgnored private var pendingFPS: Int?
    @ObservationIgnored private var lastPoseTime = -Double.infinity
    @ObservationIgnored private var lastBodyVisible = false
    /// Keeps the watcher on one person when neighbours are in the picture (see `LiveFollower`).
    @ObservationIgnored private var follower = LiveFollower()
    @ObservationIgnored private var followAspect = 9.0 / 16.0
    @ObservationIgnored private var peopleInView = 0
    @ObservationIgnored private var micAllowed = false
    @ObservationIgnored private var camera: AVCaptureDevice?
    @ObservationIgnored private var lightCounter = 0
    @ObservationIgnored private var lastLightOK = true
    @ObservationIgnored private var lastSteady = true
    @ObservationIgnored private var lastLean = (side: 0.0, back: 0.0)
    @ObservationIgnored private var notedLean = false
    @ObservationIgnored private var sawFrame = false
    @ObservationIgnored private var sawGolfer = false
    /// The phone took the camera away (another app in front, a call). It gives it back by itself.
    @ObservationIgnored private var interrupted = false
    @ObservationIgnored private var restartedAfterError = false
    /// A recording has been asked for and its file has not been handed back yet.
    @ObservationIgnored private var fileOpen = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()

    private func ui(_ block: @escaping () -> Void) {
        DispatchQueue.main.async(execute: block)
    }

    // MARK: Control

    func start(targetFPS: Int) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                Diagnostics.note("Range: camera access refused")
                self.ui { self.errorMessage = "Camera access is off. Turn it on in Settings > SwingLab." }
                return
            }
            // The microphone is optional: with it, clips carry sound, so impact can be timed by ear.
            AVCaptureDevice.requestAccess(for: .audio) { micGranted in
                self.queue.async {
                    self.micAllowed = micGranted
                    do {
                        try self.configure(targetFPS: targetFPS)
                        if !self.session.isRunning { self.session.startRunning() }
                        self.running = true
                        self.beginRecording()
                    } catch {
                        let message = error.localizedDescription
                        Diagnostics.note("Range: camera setup failed: \(message)")
                        self.ui { self.errorMessage = message }
                    }
                }
            }
        }
        startSteadyCheck()
        watchForInterruptions()
    }

    /// The phone takes the camera away whenever another app comes to the front or a call arrives,
    /// and hands it back afterwards. Without this the session would sit on an error until reopened.
    private func watchForInterruptions() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification,
                                            object: session, queue: nil) { [weak self] note in
            let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue ?? 0
            self?.queue.async {
                guard let self else { return }
                self.interrupted = true
                Diagnostics.note("Range: camera taken away by the phone (reason \(reason))")
                if self.running {
                    self.ui { self.status = "Paused — camera is busy" }
                }
            }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification,
                                            object: session, queue: nil) { [weak self] _ in
            self?.queue.async {
                guard let self else { return }
                self.interrupted = false
                Diagnostics.note("Range: camera given back")
                guard self.running else { return }
                if self.micAllowed { try? AVAudioSession.sharedInstance().setActive(true) }
                if !self.session.isRunning { self.session.startRunning() }
                self.sawFrame = false
                self.ui { self.errorMessage = nil }
                // If the camera isn't delivering yet, recording starts with its first picture instead.
                self.beginRecording()
            }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification,
                                            object: session, queue: nil) { [weak self] note in
            let code = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.code ?? 0
            self?.queue.async {
                guard let self else { return }
                Diagnostics.note("Range: camera stopped with error \(code)")
                // One fresh start per session: enough for the phone's media service restarting,
                // without looping on a fault that keeps coming back.
                guard self.running, !self.interrupted, !self.restartedAfterError else { return }
                self.restartedAfterError = true
                if !self.session.isRunning { self.session.startRunning() }
                Diagnostics.note(self.session.isRunning ? "Range: camera started again" : "Range: camera would not start again")
                self.beginRecording()
            }
        })
    }

    private func stopWatchingForInterruptions() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }

    /// Watches the phone's own motion sensors: a phone that is moving can't measure hip or head movement.
    private func startSteadyCheck() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] data, _ in
            guard let self, let d = data else { return }
            let turn = (d.rotationRate.x * d.rotationRate.x + d.rotationRate.y * d.rotationRate.y
                        + d.rotationRate.z * d.rotationRate.z).squareRoot()
            let push = (d.userAcceleration.x * d.userAcceleration.x + d.userAcceleration.y * d.userAcceleration.y
                        + d.userAcceleration.z * d.userAcceleration.z).squareRoot()
            let still = turn < 0.08 && push < 0.04
            if still != self.lastSteady {
                self.lastSteady = still
                self.ui { self.steady = still }
            }
            // A phone leaning sideways turns every posture angle by the same amount.
            let lean = SetupGuide.lean(gravityX: d.gravity.x, gravityY: d.gravity.y, gravityZ: d.gravity.z)
            if abs(lean.side - self.lastLean.side) > 0.5 || abs(lean.back - self.lastLean.back) > 2 {
                self.lastLean = lean
                self.ui {
                    self.leanSide = lean.side
                    self.leanBack = lean.back
                }
            }
            if still, !self.notedLean {
                self.notedLean = true
                Diagnostics.note(String(format: "Range: phone leans %.1f° sideways, %.0f° back", lean.side, lean.back))
            }
        }
    }

    func stop() {
        queue.async {
            self.running = false
            if self.movieOutput.isRecording {
                self.discard = true
                self.movieOutput.stopRecording()
            }
            if self.session.isRunning { self.session.stopRunning() }
        }
        motion.stopDeviceMotionUpdates()
        stopWatchingForInterruptions()
    }

    func changeFPS(_ fps: Int) {
        queue.async {
            if self.movieOutput.isRecording {
                self.pendingFPS = fps
                self.discard = true
                self.stopping = true
                self.movieOutput.stopRecording()
            } else {
                try? self.configure(targetFPS: fps)
                self.running = true
                self.ui { self.errorMessage = nil }
                self.beginRecording()
            }
        }
    }

    // MARK: Setup

    private enum RangeError: LocalizedError {
        case noCamera, setup
        var errorDescription: String? {
            switch self {
            case .noCamera: return "No back camera found."
            case .setup: return "Couldn't set up the camera."
            }
        }
    }

    private func configure(targetFPS: Int) throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw RangeError.noCamera
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if !configured {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { throw RangeError.setup }
            session.addInput(input)
            camera = device
            if micAllowed, let mic = AVCaptureDevice.default(for: .audio),
               let micInput = try? AVCaptureDeviceInput(device: mic), session.canAddInput(micInput) {
                // Set the audio route ourselves so spoken results come out of the loudspeaker
                // (or AirPods) instead of the quiet earpiece.
                session.automaticallyConfiguresApplicationAudioSession = false
                let audio = AVAudioSession.sharedInstance()
                try? audio.setCategory(.playAndRecord, mode: .videoRecording,
                                       options: [.defaultToSpeaker, .allowBluetoothA2DP])
                try? audio.setActive(true)
                session.addInput(micInput)
                ui { self.micOn = true }
            }
            guard session.canAddOutput(movieOutput) else { throw RangeError.setup }
            session.addOutput(movieOutput)
            guard session.canAddOutput(dataOutput) else { throw RangeError.setup }
            dataOutput.alwaysDiscardsLateVideoFrames = true
            dataOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            dataOutput.setSampleBufferDelegate(self, queue: queue)
            session.addOutput(dataOutput)
            configured = true
        }

        // Pick the HD format that gets closest to the requested frame rate.
        var best: AVCaptureDevice.Format?
        var bestFPS = 0.0
        var bestWidth: Int32 = 0
        for format in device.formats {
            let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            guard dims.width >= 1280, dims.width <= 1920 else { continue }
            let maxRate = format.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 0
            let fps = min(maxRate, Double(targetFPS))
            if fps > bestFPS || (fps == bestFPS && dims.width > bestWidth) {
                best = format
                bestFPS = fps
                bestWidth = dims.width
            }
        }
        if let best, bestFPS >= 30 {
            try device.lockForConfiguration()
            device.activeFormat = best
            let frameDuration = CMTime(value: 1, timescale: CMTimeScale(bestFPS.rounded()))
            device.activeVideoMinFrameDuration = frameDuration
            device.activeVideoMaxFrameDuration = frameDuration
            // Keep each frame sharp: cap the shutter at 1/1000 s, as swing-timing guides recommend.
            // The phone raises ISO to compensate, so dim light gets grainier rather than blurrier.
            let cap = CMTime(value: 1, timescale: 1000)
            device.activeMaxExposureDuration = CMTimeCompare(cap, best.minExposureDuration) < 0
                ? best.minExposureDuration : cap
            device.unlockForConfiguration()
        }

        // Tag the movie as portrait.
        if let connection = movieOutput.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }

        let shown = Int(bestFPS.rounded())
        var aspect = 9.0 / 16.0
        if let best {
            let d = CMVideoFormatDescriptionGetDimensions(best.formatDescription)
            if d.width > 0 { aspect = Double(d.height) / Double(d.width) }    // sensor is landscape; we show it upright
            let microphone = micAllowed ? "on" : "off"
            Diagnostics.note("Range: camera set to \(d.width)x\(d.height) at \(shown) fps (asked for \(targetFPS)), microphone \(microphone)")
        } else {
            Diagnostics.note("Range: no suitable camera format found (asked for \(targetFPS) fps)")
        }
        sawFrame = false
        sawGolfer = false
        follower = LiveFollower()
        followAspect = aspect
        ui {
            self.activeFPS = shown
            self.videoAspect = aspect
        }
    }

    private func beginRecording() {
        // While the phone has the camera, recording can't start; it starts when the camera comes back.
        guard running, !interrupted, session.isRunning, !fileOpen, !movieOutput.isRecording else { return }
        fileOpen = true
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("range-\(UUID().uuidString).mov")
        phase = .waiting
        pendingSpan = nil
        discard = false
        stopping = false
        movieOutput.startRecording(to: url, recordingDelegate: self)
        ui { self.status = "Watching for your swing" }
    }

    // MARK: Live swing detection

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let t = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        if !sawFrame {
            sawFrame = true
            Diagnostics.note(movieOutput.isRecording ? "Range: camera pictures arriving while recording"
                             : "Range: camera pictures arriving, not recording yet")
        }
        // Pictures are arriving but nothing is being recorded (the camera has just come back).
        if running, !interrupted, !stopping, !fileOpen { beginRecording() }
        guard t.isFinite, t - lastPoseTime >= 1.0 / 20.0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastPoseTime = t

        // The sensor delivers landscape frames; `.right` tells Vision the phone is upright.
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        try? handler.perform([poseRequest])

        // Keep to one person. With golfers in the next bays, taking the biggest body in each
        // picture would mix one person's raised hands with another's lowered ones.
        let bodies = PoseExtractor.bodies(in: poseRequest.results ?? [])
        peopleInView = bodies.count
        var midSwing = false
        switch phase {
        case .up, .hit: midSwing = true
        default: break
        }
        let movedBefore = follower.changes
        let joints = follower.follow(bodies, t: t, aspect: followAspect, midSwing: midSwing)
        if follower.changes != movedBefore {
            // Somebody else is being watched now: what the last person's hands did doesn't count.
            if case .hit = phase {} else { phase = .waiting }
        }

        // Publish the whole skeleton so the screen can draw it over the live camera picture.
        let live = joints.map { PoseFrame(t: t, joints: $0) }
        ui { self.liveFrame = live }

        var best: (hands: Double, shoulders: Double, hips: Double)?
        var bestSize = 0.0
        if let joints {
            func y(_ names: [Joint]) -> Double? {
                let ys = names.compactMap { name -> Double? in
                    guard let p = joints[name.rawValue], p.c > 0.15 else { return nil }
                    return Double(p.y)
                }
                return ys.isEmpty ? nil : ys.reduce(0, +) / Double(ys.count)
            }
            if let hands = y([.leftWrist, .rightWrist]),
               let shoulders = y([.leftShoulder, .rightShoulder]),
               let hips = y([.leftHip, .rightHip]) {
                bestSize = hips - shoulders
                best = (hands, shoulders, hips)
            }
        }

        let visible = best != nil && bestSize > 0.05
        if visible != lastBodyVisible {
            lastBodyVisible = visible
            // Noted once per start: people walk in and out of the picture all session.
            if visible, !sawGolfer {
                sawGolfer = true
                Diagnostics.note("Range: golfer in view, framing \(SetupGuide.framing(live)), \(peopleInView) people in the picture")
            }
            ui { self.bodyVisible = visible }
        }

        if let best, visible {
            let torso = bestSize
            let low = best.hands > best.hips - 0.15 * torso
            let high = best.hands < best.shoulders + 0.3 * torso
            step(low: low, high: high, t: t)
        } else {
            // Nobody to watch in this picture. Time still passes: a swing already seen is saved
            // when it is due, and raised hands that never came down are forgotten.
            step(low: false, high: false, t: t)
        }

        // Light check: with the shutter capped at 1/1000 s, dim light shows up as the camera running out of ISO.
        lightCounter += 1
        if lightCounter % 10 == 0, let camera {
            let ok = camera.iso < camera.activeFormat.maxISO * 0.7
            if ok != lastLightOK {
                lastLightOK = ok
                ui { self.lightOK = ok }
            }
        }

        // Throw away idle footage so the file never gets large. Starting a fresh file loses the
        // moments before it, so a swing begun right after one is saved without its address. With
        // nobody set up to swing that costs nothing; with a golfer standing over the ball it is
        // put off for longer, since most shots at the range come within 45 seconds of the last.
        if !stopping, movieOutput.isRecording {
            let recorded = movieOutput.recordedDuration.seconds
            switch phase {
            case .waiting where recorded > 20, .ready where recorded > (visible ? 45 : 20):
                discard = true
                stopping = true
                movieOutput.stopRecording()
            default:
                break
            }
        }
    }

    private func step(low: Bool, high: Bool, t: Double) {
        guard !stopping else { return }
        switch phase {
        case .waiting:
            if low { phase = .ready }
        case .ready:
            if high { phase = .up(firstHigh: t, lastHigh: t) }
        case .up(let first, let last):
            if t - first > 8 {
                phase = .waiting                        // resting the club on a shoulder, not swinging
            } else if high {
                phase = .up(firstHigh: first, lastHigh: t)
            } else if low {
                // A real downswing gets from shoulder height to hip height in about 0.1-0.2 s.
                // 0.3 s lets slower swings through but rejects lowering the club or a lazy rehearsal.
                phase = (t - last < 0.3) ? .hit(firstHigh: first, impact: t) : .ready
            } else if t - last > 3 {
                phase = .waiting
            }
        case .hit(let first, let impact):
            if t - impact >= 1.2 {
                let wanted = (t - first) + 2.5          // keep 2.5 s before the hands reached the top
                pendingSpan = wanted
                let recorded = movieOutput.recordedDuration.seconds
                Diagnostics.note(String(format: "Range: swing spotted, keeping the last %.1f s of %.1f s recorded%@; %d people in the picture, watched person changed %d times",
                                        wanted, recorded, recorded < wanted ? " (start of the swing may be missing)" : "",
                                        peopleInView, follower.changes))
                stopping = true
                movieOutput.stopRecording()
                ui {
                    self.status = "Got it — measuring…"
                    AudioServicesPlaySystemSound(1057)
                }
            }
        }
    }

    // MARK: Recording finished

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        var failed = false
        if let nsError = error as NSError? {
            failed = (nsError.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) != true
        }
        let message = error?.localizedDescription ?? ""
        let code = (error as NSError?)?.code ?? 0

        queue.async {
            let span = self.pendingSpan
            let discard = self.discard
            self.pendingSpan = nil
            self.fileOpen = false

            // The phone took the camera (another app, a call): not a fault, and nothing to keep.
            // Recording starts again by itself when the camera comes back.
            if failed, self.interrupted || self.session.isInterrupted {
                Diagnostics.note("Range: recording cut short while the camera was away")
                try? FileManager.default.removeItem(at: outputFileURL)
                self.stopping = false
                return
            }

            if failed {
                Diagnostics.note("Range: recording failed (error \(code)): \(message)")
                try? FileManager.default.removeItem(at: outputFileURL)
                if self.running {
                    self.running = false
                    self.ui {
                        self.errorMessage = "Recording stopped (\(message)). Try a lower frame rate from the fps menu."
                        self.status = "Paused"
                    }
                }
                return
            }

            if let fps = self.pendingFPS {
                self.pendingFPS = nil
                try? self.configure(targetFPS: fps)
            }
            self.beginRecording()       // keep watching while the last swing is processed

            guard let span, !discard else {
                try? FileManager.default.removeItem(at: outputFileURL)
                return
            }
            let callback = self.onClip
            Task {
                let clip = await RangeSession.trim(outputFileURL, lastSeconds: span)
                Diagnostics.note(clip == nil ? "Range: clip could not be cut out of the recording" : "Range: clip cut out")
                try? FileManager.default.removeItem(at: outputFileURL)
                if let clip {
                    await MainActor.run { callback?(clip) }
                }
            }
        }
    }

    /// Keeps only the last `lastSeconds` of a recording (no re-encoding).
    private static func trim(_ url: URL, lastSeconds: Double) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite else { return nil }
        let start = max(0, duration.seconds - lastSeconds)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            return nil
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("swing-\(UUID().uuidString).mov")
        export.outputURL = out
        export.outputFileType = .mov
        export.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: duration)
        await export.export()
        return export.status == .completed ? out : nil
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// Corner marks around the part of the camera picture the golfer should stand in.
struct SetupZone: Shape {
    /// Where the camera picture sits on screen.
    var picture: CGRect

    func path(in rect: CGRect) -> Path {
        let zone = CGRect(x: picture.minX + picture.width * SetupGuide.zoneLeft,
                          y: picture.minY + picture.height * SetupGuide.zoneTop,
                          width: picture.width * (SetupGuide.zoneRight - SetupGuide.zoneLeft),
                          height: picture.height * (SetupGuide.zoneBottom - SetupGuide.zoneTop))
        let arm = min(zone.width, zone.height) * 0.12
        var path = Path()
        for (corner, dx, dy) in [(CGPoint(x: zone.minX, y: zone.minY), 1.0, 1.0),
                                 (CGPoint(x: zone.maxX, y: zone.minY), -1.0, 1.0),
                                 (CGPoint(x: zone.minX, y: zone.maxY), 1.0, -1.0),
                                 (CGPoint(x: zone.maxX, y: zone.maxY), -1.0, -1.0)] {
            path.move(to: CGPoint(x: corner.x + arm * dx, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + arm * dy))
        }
        return path
    }
}

/// Prop the phone up, hit balls, and every swing is clipped, measured and replayed in slow motion.
struct RangeModeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @AppStorage("leftHanded") private var leftHanded = false
    @AppStorage("defaultClub") private var club = "7 Iron"
    @AppStorage("rangeFPS") private var fps = 240
    @AppStorage("rangeBodyLines") private var showBodyLines = true
    @AppStorage("focusArea") private var focusRaw = FocusArea.auto.rawValue
    @AppStorage("voiceMode") private var voiceRaw = VoiceMode.whenOff.rawValue
    /// Quiet results: a small line that fades by itself, instead of a card with a looping replay.
    @AppStorage("rangeCompact") private var compact = true
    /// With headphones in, feedback is private, so every swing gets a spoken verdict and one pointer.
    @AppStorage("headphoneCoach") private var headphoneCoach = true
    @State private var headphones = false
    @AppStorage("rangeOnlyShots") private var onlyShots = false
    @Query(sort: \Swing.date, order: .reverse) private var history: [Swing]
    @AppStorage("cameraAngle") private var cameraAngle = "dtl"

    @State private var session = RangeSession()
    @State private var importer = SwingImporter()
    @State private var pending: [URL] = []
    @State private var processing = false
    @State private var count = 0
    @State private var lastSwing: Swing?
    @State private var replay: PlayerController?
    @State private var cardFocus = FocusArea.earlyExtension
    @State private var cardNote: String?
    @State private var expanded = false
    @State private var speaker = Speaker()
    @State private var skipped = 0
    // The session as a whole: what you usually do (from before today) and every swing since the camera opened.
    @State private var baseline = PersonalBaseline()
    @State private var sessionMetrics: [SwingMetrics] = []
    @State private var glanceVisible = false
    @State private var glanceTask: Task<Void, Never>?
    @State private var showSummary = false
    @State private var saidLimit = false

    private var voice: VoiceMode { VoiceMode(rawValue: voiceRaw) ?? .whenOff }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: session.session).ignoresSafeArea()

            // Body lines drawn over the live camera picture, updated about 20 times a second.
            if showBodyLines, let frame = session.liveFrame {
                GeometryReader { geo in
                    let rect = AVMakeRect(aspectRatio: CGSize(width: session.videoAspect, height: 1),
                                          insideRect: CGRect(origin: .zero, size: geo.size))
                    Canvas { context, _ in
                        OverlayRenderer.drawSkeleton(&context, frame: frame, rect: rect)
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            // Where to stand, shown only until the golfer is framed well.
            if framing != .good, lastSwing == nil || replay == nil {
                GeometryReader { geo in
                    let rect = AVMakeRect(aspectRatio: CGSize(width: session.videoAspect, height: 1),
                                          insideRect: CGRect(origin: .zero, size: geo.size))
                    SetupZone(picture: rect)
                        .stroke(Theme.watch.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            VStack(spacing: 12) {
                topBar
                statusChip
                setupChecks
                HStack {
                    Spacer()
                    Button { showBodyLines.toggle() } label: {
                        chip(showBodyLines ? "Body lines on" : "Body lines off")
                    }
                    .foregroundStyle(.white)
                }
                Spacer()
                if let lastSwing, let replay {
                    scoreCard(lastSwing, replay)
                } else if let lastSwing, glanceVisible {
                    glanceLine(lastSwing)
                        .transition(.opacity)
                }
            }
            .padding()
        }
        // Everything here sits over the camera picture, so it keeps the dark colours in either theme.
        .environment(\.colorScheme, .dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            baseline = PersonalBaseline.make(from: history.prefix(PersonalBaseline.window).compactMap { $0.metrics })
            session.onClip = { url in enqueue(url) }
            session.start(targetFPS: fps)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            headphones = Speaker.headphonesConnected
        }
        .task {
            // The audio route settles a moment after the camera starts.
            try? await Task.sleep(for: .seconds(1))
            headphones = Speaker.headphonesConnected
        }
        .sheet(isPresented: $showSummary, onDismiss: { dismiss() }) {
            SessionSummarySheet(summary: SessionSummary.make(swings: sessionMetrics, baseline: baseline)) {
                showSummary = false
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            session.stop()
            replay?.teardown()
        }
    }

    private var topBar: some View {
        HStack {
            Button { endSession() } label: {
                Image(systemName: "xmark").font(.headline).padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
            Spacer()
            Menu {
                ForEach(Swing.clubs, id: \.self) { c in
                    Button(c) { club = c }
                }
            } label: {
                chip(club)
            }
            Menu {
                ForEach([60, 120, 240], id: \.self) { f in
                    Button("\(f) fps") {
                        fps = f
                        session.changeFPS(f)
                    }
                }
            } label: {
                chip(session.activeFPS > 0 ? "\(session.activeFPS) fps" : "fps")
            }
            Menu {
                Button("Down the line") { cameraAngle = "dtl" }
                Button("Face-on") { cameraAngle = "faceOn" }
            } label: {
                chip(cameraAngle == "faceOn" ? "Face-on" : "DTL")
            }
            chip("\(count)")
        }
        .foregroundStyle(.white)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.bold())
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
    }

    @ViewBuilder
    private var statusChip: some View {
        if let error = session.errorMessage ?? importer.errorMessage {
            Text(error)
                .font(.subheadline)
                .padding(12)
                .background(Theme.fault.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
        } else {
            HStack(spacing: 8) {
                Circle()
                    .fill(session.bodyVisible ? Theme.good : Theme.watch)
                    .frame(width: 10, height: 10)
                Text(processing ? "Measuring your swing…"
                     : (session.bodyVisible ? session.status : "Step into frame — whole body visible"))
                    .font(.subheadline.bold())
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .foregroundStyle(.white)
        }
    }

    // MARK: Processing clips one at a time

    private func enqueue(_ url: URL) {
        pending.append(url)
        guard !processing else { return }
        processing = true
        Task {
            while !pending.isEmpty {
                let next = pending.removeFirst()
                if let swing = await importer.importVideo(from: next, club: club, leftHanded: leftHanded,
                                                          faceOn: cameraAngle == "faceOn", context: context) {
                    if onlyShots, swing.metrics?.ballStruck == false {
                        // No strike heard: a practice swing. Don't keep it.
                        VideoStore.delete(swing.videoFileName)
                        context.delete(swing)
                        skipped += 1
                        if voice == .always { speaker.say("Practice swing, not saved.") }
                    } else {
                        count += 1
                        sessionMetrics.append(swing.metrics ?? SwingMetrics())
                        showReplay(of: swing)
                    }
                }
            }
            processing = false
        }
    }

    /// The summary waits until you close the session, so nothing interrupts you between shots.
    private func endSession() {
        glanceTask?.cancel()
        if sessionMetrics.count >= 2 {
            session.stop()
            replay?.teardown()
            replay = nil
            showSummary = true
        } else {
            dismiss()
        }
    }

    private func showReplay(of swing: Swing) {
        replay?.teardown()
        replay = nil
        lastSwing = swing
        expanded = false
        announce(swing)
        if compact {
            // A line that fades by itself. No video starts unless you tap it.
            withAnimation { glanceVisible = true }
            glanceTask?.cancel()
            glanceTask = Task {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { withAnimation { glanceVisible = false } }
            }
        } else {
            openCard(swing)
        }
    }

    private func openCard(_ swing: Swing) {
        glanceTask?.cancel()
        glanceVisible = false
        replay?.teardown()
        let controller = PlayerController(url: swing.videoURL)
        controller.rate = 0.25
        if let m = swing.metrics, let a = m.addressTime, let i = m.impactTime {
            let start = max(0, a - 0.3)
            controller.loopRange = start...(i + 0.6)
            controller.seek(to: start)
        } else {
            controller.loopRange = 0...1_000_000
        }
        controller.play()
        replay = controller
        lastSwing = swing
    }

    private func announce(_ swing: Swing) {
        // Work out the focus area (for Automatic: the most common fault in the last ten swings) and say the result.
        let recent = history.prefix(10).compactMap { $0.metrics }
        let choice = PracticeChoice(raw: focusRaw)
        if let m = swing.metrics, m.tempoRatio != nil {
            // Working on a miss: lead with whichever of its usual causes showed on this swing.
            let lead = choice.lead(for: m, recent: recent)
            cardFocus = lead.area
            cardNote = lead.note
        } else {
            if case .area(let chosen) = choice {
                cardFocus = chosen.resolved(recent: recent)
            } else {
                cardFocus = FocusArea.mostCommonFault(in: recent)
            }
            cardNote = nil
        }
        headphones = Speaker.headphonesConnected
        let coaching = headphoneCoach && headphones
        if let m = swing.metrics {
            if coaching {
                speaker.say(Coaching.line(for: m, focus: cardFocus, baseline: baseline))
            } else if let line = voice.line(for: m, focus: cardFocus) {
                speaker.say(line)
            }
        } else if coaching || voice != .never, swing.poseData == nil, !saidLimit {
            // Said once a session, not after every swing.
            saidLimit = true
            speaker.say("Saved for replay. Free analyses are used up this month.")
        }
        // Send the verdict to the Apple Watch, if one is listening.
        if let m = swing.metrics {
            let top = m.scorecard(focus: cardFocus).headline
            PhoneWatchLink.shared.sendVerdict(headline: top?.headline ?? (m.tempoRatio == nil ? "No swing found" : "Swing saved"),
                                              value: top?.value ?? "", severity: top?.severity)
        }
    }

    // MARK: Setup checks

    private var framing: SetupGuide.Framing { SetupGuide.framing(session.liveFrame) }

    @ViewBuilder
    private var setupChecks: some View {
        let framing = framing
        let lean = SetupGuide.message(side: session.leanSide, back: session.leanBack)
        let problems: [String] = [
            SetupGuide.message(for: framing),
            session.steady ? nil : "The phone is moving. Prop it somewhere solid.",
            lean,
            session.lightOK ? nil : "It's dim here, so the picture will be grainy and tracking less reliable."
        ].compactMap { $0 }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                checkChip("Body", framing == .good)
                checkChip("Phone", session.steady && lean == nil)
                checkChip("Light", session.lightOK)
                checkChip("Sound", session.micOn)
                if headphones, headphoneCoach {
                    Label("Coaching", systemImage: "headphones")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                Spacer()
            }
            if let first = problems.first {
                Text(first)
                    .font(.footnote.bold())
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .foregroundStyle(.white)
    }

    private func checkChip(_ title: String, _ ok: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Theme.good : Theme.watch)
            Text(title)
        }
        .font(.caption.bold())
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
    }

    // MARK: Scorecard

    private func severityIcon(_ s: Severity) -> some View {
        Image(systemName: s.symbol).foregroundStyle(s.color)
    }

    /// The quiet result: one line you can read from where you stand. It fades after a few seconds; tap it for the full card.
    private func glanceLine(_ swing: Swing) -> some View {
        let metrics = swing.metrics
        let top = metrics?.scorecard(focus: cardFocus).headline
        let title: String = {
            if let top { return top.headline }
            if swing.poseData == nil { return "Saved for replay" }
            return metrics?.tempoRatio == nil ? "No full swing found" : "Swing saved"
        }()
        return Button { openCard(swing) } label: {
            HStack(spacing: 12) {
                if let top {
                    severityIcon(top.severity).font(.largeTitle)
                } else {
                    Image(systemName: "video.fill").font(.title)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.bold())
                    if let metrics, let phrase = baseline.phrase(cardFocus, metrics) {
                        Text(phrase).font(.subheadline)
                    }
                }
                Spacer()
                if let top {
                    Text(top.value).font(.title.bold().monospacedDigit())
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the replay and full scorecard")
    }

    /// One big verdict on what you're working on, a few numbers, and more on request.
    private func scoreCard(_ swing: Swing, _ replay: PlayerController) -> some View {
        let metrics = swing.metrics
        let card = metrics?.scorecard(focus: cardFocus)
        let rows = Array((card?.rows ?? []).prefix(expanded ? 6 : 3))
        let drill = metrics?.findings.first { $0.drill != nil && $0.severity != .good }?.drill

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                PlayerLayerView(player: replay.player)
                    .frame(width: 104, height: 184)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 8) {
                    if metrics?.ballStruck == false {
                        Text("Practice swing · no ball heard").font(.caption).foregroundStyle(.secondary)
                    }
                    if swing.poseData == nil {
                        Text("Replay only").font(.headline)
                        Text("This month's free analyses are used. The clip is saved; enter an invite code on the Swings tab to measure it.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let h = card?.headline {
                        HStack(alignment: .top, spacing: 8) {
                            severityIcon(h.severity).font(.title)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.headline).font(.title3.bold())
                                Text(h.value).font(.title2.bold().monospacedDigit())
                                if let metrics, let phrase = baseline.phrase(cardFocus, metrics) {
                                    Text(phrase).font(.caption.bold())
                                }
                                if expanded, let cardNote { Text(cardNote).font(.caption) }
                                if expanded { Text(h.note).font(.caption2).foregroundStyle(.secondary) }
                            }
                        }
                    } else if metrics?.tempoRatio == nil, swing.poseData != nil {
                        Text("No full swing found").font(.headline)
                    }
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                severityIcon(row.severity).font(.subheadline)
                                Text(row.name).font(.subheadline)
                                Spacer()
                                Text(row.value).font(.subheadline.bold().monospacedDigit())
                            }
                            if expanded { Text(row.note).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            if let wrist = PhoneWatchLink.shared.lastWrist, Date().timeIntervalSince(wrist.received) < 30 {
                Text(String(format: "Apple Watch: wrist tempo %.1f : 1 (experimental)", wrist.tempo))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if expanded, let drill {
                Text(drill)
                    .font(.caption)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Button(expanded ? "Less detail" : "More detail") { expanded.toggle() }
                    .buttonStyle(.bordered)
                Spacer()
                Button("Hide") {
                    replay.teardown()
                    self.replay = nil
                    lastSwing = nil
                }
            }
            .font(.subheadline)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(.white)
        .id(swing.id)
    }
}

/// Reads results aloud so you don't have to walk to the phone between shots.
@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()

    /// True when sound is going to wired or Bluetooth headphones rather than the phone's speaker.
    static var headphonesConnected: Bool {
        let personal: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { personal.contains($0.portType) }
    }

    func say(_ text: String) {
        guard !text.isEmpty else { return }
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.5
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.preferredLanguages.first ?? "en-US")
        synthesizer.speak(utterance)
    }
}
