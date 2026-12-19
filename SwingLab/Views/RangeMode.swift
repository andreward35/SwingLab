import SwiftUI
import SwiftData
import AVFoundation
import Vision
import AudioToolbox
import CoreMotion
import UIKit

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
    /// The angle the lens sees along the picture's long side, as the phone gives it for the
    /// format in use; nil until the camera is set up.
    var fieldOfView: Double?
    /// What the camera is now, for the ball's numbers.
    var ballCamera: BallCamera? {
        guard let fieldOfView, fieldOfView > 10 else { return nil }
        return BallCamera(longSideFieldOfView: fieldOfView, leanBack: leanBack, leanSide: leanSide, measured: true)
    }
    var micOn = false
    /// False until the camera's first picture arrives, and again whenever the phone takes the camera away.
    var cameraLive = false
    /// The phone has taken the camera for something else (a call, another app).
    var cameraAway = false
    /// A short message about the last swing that the screen shows for a few seconds.
    var notice: String?
    /// How many swings were seen but not kept because their beginning wasn't recorded.
    var missedStarts = 0

    let session = AVCaptureSession()
    @ObservationIgnored var onClip: ((URL) -> Void)?

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "swinglab.range")
    private let movieOutput = AVCaptureMovieFileOutput()
    private let dataOutput = AVCaptureVideoDataOutput()
    private let poseRequest = VNDetectHumanBodyPoseRequest()

    /// Decides "that was a swing" from where the hands are in each picture.
    @ObservationIgnored private var spotter = SwingSpotter()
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
    /// Recordings that ended in an error one after another; the session carries on until the third.
    @ObservationIgnored private var failuresInARow = 0
    /// The screen has closed. Nothing may start after this.
    @ObservationIgnored private var closed = false
    @ObservationIgnored private var soundKept = false
    @ObservationIgnored private var pictureCheck = 0
    @ObservationIgnored private var stillness = Stillness()
    // Counted for Diagnostics, so a swing that wasn't caught leaves a trace.
    @ObservationIgnored private var poseChecks = 0
    @ObservationIgnored private var swingsSpotted = 0
    @ObservationIgnored private var missedStartCount = 0
    @ObservationIgnored private var idleRestarts = 0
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
                    // The screen was closed while the permission question was up.
                    guard !self.closed else { return }
                    self.micAllowed = micGranted
                    do {
                        try self.configure(targetFPS: targetFPS)
                        if !self.session.isRunning { self.session.startRunning() }
                        self.running = true
                        self.expectPictures()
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

    /// A camera that started but sends nothing would otherwise look like "Step into frame" for ever.
    private func expectPictures() {
        pictureCheck += 1
        let asked = pictureCheck
        queue.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.pictureCheck == asked, self.running, !self.interrupted, !self.sawFrame else { return }
            let state = self.session.isRunning ? "running" : "not running"
            Diagnostics.note("Range: no camera pictures 6 s after starting (camera \(state))")
            self.ui { self.errorMessage = "The camera isn't sending pictures. Close range mode and open it again." }
        }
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
                self.lastBodyVisible = false
                Diagnostics.note("Range: camera taken away by the phone (reason \(reason))")
                self.ui {
                    // Nothing is being watched: don't leave the last body lines frozen on screen.
                    self.cameraLive = false
                    self.cameraAway = true
                    self.liveFrame = nil
                    self.bodyVisible = false
                    if self.running { self.status = "Paused — camera is busy" }
                }
            }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification,
                                            object: session, queue: nil) { [weak self] _ in
            self?.queue.async {
                guard let self else { return }
                self.interrupted = false
                self.ui { self.cameraAway = false }
                Diagnostics.note("Range: camera given back")
                guard self.running else { return }
                if self.micAllowed { try? AVAudioSession.sharedInstance().setActive(true) }
                if !self.session.isRunning { self.session.startRunning() }
                self.sawFrame = false
                self.ui {
                    self.errorMessage = nil
                    self.status = "Starting camera…"
                }
                self.expectPictures()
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
                self.sawFrame = false
                self.expectPictures()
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
        // One reading at a time: the values below are only ever touched from this queue.
        motionQueue.maxConcurrentOperationCount = 1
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

    /// `keepSound`: the summary is about to be spoken, and handing the sound back now would cut
    /// it off. The next plain `stop()` (when the screen closes) hands it back.
    func stop(keepSound: Bool = false) {
        queue.async {
            let wasOpen = !self.closed
            self.closed = true
            self.running = false
            if self.movieOutput.isRecording {
                self.discard = true
                self.movieOutput.stopRecording()
            }
            // Stopped even when it says it is not running: a camera the phone has taken away
            // for a call reports that, and would come back on by itself afterwards.
            self.session.stopRunning()
            // Let go of the screen, which would otherwise be kept alive by this for good. A clip
            // already being cut out keeps its own way back.
            if !self.fileOpen { self.onClip = nil }
            if !wasOpen {
                if self.soundKept, !keepSound {
                    self.soundKept = false
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
                return
            }
            if keepSound {
                self.soundKept = true
            } else {
                // Hand the sound back, so music another app paused can carry on.
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
            Diagnostics.note("Range: closed after \(self.swingsSpotted) swings spotted, \(self.missedStartCount) without their start, hands up without a swing \(self.spotter.handsUpNoSwing) times, \(self.idleRestarts) idle restarts")
        }
        motion.stopDeviceMotionUpdates()
        stopWatchingForInterruptions()
    }

    func changeFPS(_ fps: Int) {
        queue.async {
            guard !self.closed else { return }
            if self.fileOpen {
                // The camera can't change while a file is being written, or is just opening:
                // the change is made when that file has been handed back.
                self.pendingFPS = fps
                // Not in the middle of a swing: that swing would be thrown away. The change is
                // made when its clip has been cut out.
                if self.movieOutput.isRecording, !self.stopping, !self.spotter.midSwing {
                    self.discard = true
                    self.stopping = true
                    self.movieOutput.stopRecording()
                }
            } else {
                // Also the way out after recording has stopped with an error.
                try? self.configure(targetFPS: fps)
                self.running = true
                self.failuresInARow = 0
                if !self.interrupted, !self.session.isRunning { self.session.startRunning() }
                self.sawFrame = false
                self.ui { self.errorMessage = nil }
                self.expectPictures()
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
            let audio = AVAudioSession.sharedInstance()
            var microphoneAdded = false
            if micAllowed, let mic = AVCaptureDevice.default(for: .audio),
               let micInput = try? AVCaptureDeviceInput(device: mic), session.canAddInput(micInput) {
                // Set the audio route ourselves so spoken results come out of the loudspeaker
                // (or AirPods) instead of the quiet earpiece. Music from another app carries on.
                session.automaticallyConfiguresApplicationAudioSession = false
                do {
                    try audio.setCategory(.playAndRecord, mode: .videoRecording,
                                          options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])
                    // Without this the phone mutes the "got it" tick whenever the microphone is on.
                    try audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
                    try audio.setActive(true)
                } catch {
                    Diagnostics.note("Range: sound setup failed: \(error.localizedDescription)")
                }
                session.addInput(micInput)
                microphoneAdded = true
                ui { self.micOn = true }
            }
            if !microphoneAdded {
                // No microphone: spoken results would otherwise follow the ring/silent switch and
                // go unheard at the range, while with the microphone on they are always heard.
                do {
                    try audio.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                    try audio.setActive(true)
                } catch {
                    Diagnostics.note("Range: sound setup failed: \(error.localizedDescription)")
                }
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
            let lens = Double(best.videoFieldOfView)
            ui { self.fieldOfView = lens }
            Diagnostics.note("Range: camera set to \(d.width)x\(d.height) at \(shown) fps (asked for \(targetFPS)), microphone \(microphone), lens sees \(Int(lens.rounded())) degrees")
        } else {
            Diagnostics.note("Range: no suitable camera format found (asked for \(targetFPS) fps)")
        }
        sawFrame = false
        sawGolfer = false
        follower = LiveFollower()
        stillness = Stillness()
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
        spotter.reset()
        pendingSpan = nil
        discard = false
        stopping = false
        poseChecks = 0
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
            let recovering = running
            ui {
                self.cameraLive = true
                self.cameraAway = false
                // Clears "the camera isn't sending pictures" if they turned up late after all.
                if recovering { self.errorMessage = nil }
            }
        }
        // Pictures are arriving but nothing is being recorded (the camera has just come back).
        if running, !interrupted, !stopping, !fileOpen { beginRecording() }
        guard t.isFinite, t - lastPoseTime >= 1.0 / 20.0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastPoseTime = t
        poseChecks += 1

        // The sensor delivers landscape frames; `.right` tells Vision the phone is upright.
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        try? handler.perform([poseRequest])

        // Keep to one person. With golfers in the next bays, taking the biggest body in each
        // picture would mix one person's raised hands with another's lowered ones.
        let bodies = PoseExtractor.bodies(in: poseRequest.results ?? [])
        peopleInView = bodies.count
        let movedBefore = follower.changes
        let joints = follower.follow(bodies, t: t, aspect: followAspect, midSwing: spotter.midSwing)
        if follower.changes != movedBefore {
            // Somebody else is being watched now: what the last person's hands did doesn't count.
            if !spotter.sawImpact { spotter.reset() }
            stillness = Stillness()
        }

        // Publish the whole skeleton so the screen can draw it over the live camera picture.
        let live = joints.map { PoseFrame(t: t, joints: $0) }
        ui { self.liveFrame = live }

        // Nil when the wrists, shoulders or hips can't be seen, or the body is too far away.
        let reading = SwingSpotter.reading(joints)

        let visible = reading != nil
        if visible != lastBodyVisible {
            lastBodyVisible = visible
            // Noted once per start: people walk in and out of the picture all session.
            if visible, !sawGolfer {
                sawGolfer = true
                Diagnostics.note("Range: golfer in view, framing \(SetupGuide.framing(live)), \(peopleInView) people in the picture")
            }
            ui { self.bodyVisible = visible }
        }

        // Standing in one place, as a golfer over the ball does, or moving about between shots.
        var standingStill = false
        if let reading, let hipsAcross = reading.hipsX {
            standingStill = stillness.update(x: hipsAcross * followAspect, y: reading.hipsY, torso: reading.torso, t: t)
        } else {
            stillness = Stillness()
        }

        // With nobody to watch in this picture time still passes: a swing already seen is saved
        // when it is due, and raised hands that never came down are forgotten.
        if !stopping, let swing = spotter.step(reading, t: t) {
            finish(swing, t: t)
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
        // nobody set up to swing that costs nothing. With a golfer in the picture it waits 45
        // seconds (most shots at the range come sooner than that after the last), and then for a
        // moment when they are moving about rather than standing still over the ball. A swing
        // that still loses its start is not measured (see `step`).
        if !stopping, movieOutput.isRecording {
            let recorded = movieOutput.recordedDuration.seconds
            // A new frame rate was chosen while the file was opening, or during a swing.
            var restart = pendingFPS != nil && !spotter.midSwing
            switch spotter.phase {
            case .waiting where recorded > 20,
                 .ready where recorded > (visible ? (standingStill ? 90 : 45) : 20):
                restart = true
            default:
                break                             // hands up, coming down or a swing just seen: leave the file alone
            }
            if restart {
                if pendingFPS == nil { idleRestarts += 1 }
                discard = true
                stopping = true
                movieOutput.stopRecording()
            }
        }
    }

    /// A whole swing was seen (`SwingSpotter.afterImpact` seconds ago): stop the recording and
    /// keep the part of it that holds the swing.
    private func finish(_ swing: SwingSpotter.Swing, t: Double) {
        let first = swing.firstHigh
        let wanted = (t - first) + 2.5          // keep 2.5 s before the hands reached the top
        let recorded = movieOutput.recordedDuration.seconds
        // How long the file had been recording when the hands first went up. The backswing
        // takes most of a second to get them there (the professionals: 0.6 to 0.7 s, nearly
        // all under 1.4 s), so less than `leadNeeded` means the golfer was never recorded
        // standing still at address, and tempo would be measured from a start that isn't one.
        let lead = recorded - (t - first)
        let rate = Double(poseChecks) / max(recorded, 1)
        swingsSpotted += 1
        Diagnostics.note(String(format: "Range: swing spotted, keeping the last %.1f s of %.1f s recorded%@; %d people in the picture, watched person changed %d times, body checked %.0f times a second, hands up without a swing %d times so far",
                                wanted, recorded, lead < SwingSpotter.leadNeeded ? " (start missing: not measured)" : (recorded < wanted ? " (short lead-in)" : ""),
                                peopleInView, follower.changes, rate, spotter.handsUpNoSwing))
        stopping = true
        if lead < SwingSpotter.leadNeeded {
            // Not saved and not counted against the month's analyses.
            discard = true
            missedStartCount += 1
            movieOutput.stopRecording()
            let text = "Missed the start of that swing — the next one will count"
            ui {
                self.missedStarts += 1
                self.notice = text
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    if self.notice == text { self.notice = nil }
                }
            }
            return
        }
        pendingSpan = wanted
        movieOutput.stopRecording()
        ui {
            self.status = "Got it — measuring…"
            GotItTick.play()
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
            let callback = self.onClip
            self.pendingSpan = nil
            self.fileOpen = false
            self.stopping = false
            if self.closed { self.onClip = nil }

            // The phone took the camera (another app, a call): not a fault, and nothing to keep.
            // Recording starts again by itself when the camera comes back. The error codes are
            // checked too, because this can arrive before the notice that the camera has gone.
            let cameraAway = self.interrupted || self.session.isInterrupted
                || code == AVError.Code.sessionWasInterrupted.rawValue
            if failed, cameraAway {
                Diagnostics.note("Range: recording cut short while the camera was away")
                try? FileManager.default.removeItem(at: outputFileURL)
                return
            }

            if failed {
                Diagnostics.note("Range: recording failed (error \(code)): \(message)")
                try? FileManager.default.removeItem(at: outputFileURL)
                guard self.running else { return }
                self.failuresInARow += 1
                if self.failuresInARow <= 2 {
                    // One bad file must not end a session on a phone propped three metres away.
                    // Tried again after a pause: whatever went wrong for a moment (the sound not
                    // yet handed back after a call) would otherwise use up every try at once.
                    let tries = self.failuresInARow
                    self.queue.asyncAfter(deadline: .now() + .seconds(2 * tries)) {
                        guard self.running, !self.closed, !self.fileOpen, !self.interrupted else { return }
                        if !self.session.isRunning { self.session.startRunning() }
                        Diagnostics.note("Range: recording again after a failure (\(tries) in a row), camera \(self.session.isRunning ? "running" : "not running")")
                        self.sawFrame = false
                        self.expectPictures()
                        self.beginRecording()
                    }
                    return
                }
                self.running = false
                Diagnostics.note("Range: gave up after \(self.failuresInARow) failed recordings in a row")
                self.ui {
                    self.errorMessage = "Recording stopped (\(message)). Choose a lower frame rate from the fps menu to start again."
                    self.status = "Paused"
                }
                return
            }
            self.failuresInARow = 0

            if let fps = self.pendingFPS {
                self.pendingFPS = nil
                try? self.configure(targetFPS: fps)
            }
            self.beginRecording()       // keep watching while the last swing is processed

            guard let span, !discard else {
                try? FileManager.default.removeItem(at: outputFileURL)
                return
            }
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
    /// Clips waiting to be measured, each with the club and camera angle chosen when it was hit.
    @State private var pending: [(url: URL, club: String, faceOn: Bool, camera: BallCamera?)] = []
    /// Set when the session is ended while a swing is still being measured: the summary waits.
    @State private var speakSummary = false
    @State private var concluded = false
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
    /// Says the setup checks aloud and looks after a hot or flat phone (see RangeMinder.swift).
    @State private var minder = RangeMinder()
    @State private var care = PhoneCare()
    /// Rests and ends the session by itself when the golfer has walked off (see RangeMinder.swift).
    @State private var rest = SessionRest()
    /// The speed to go back to when the golfer returns from a rest. Nil while not resting.
    @State private var fpsBeforeRest: Int?
    @State private var heatLimited = false
    @State private var screenHeld = false
    @State private var lastSpaceCheck = 0.0
    /// Set once the session is over, and never cleared: the summary closing must not start the
    /// minding, or a second ending, again.
    @State private var ended = false

    private var voice: VoiceMode { VoiceMode(rawValue: voiceRaw) ?? .whenOff }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: session.session).ignoresSafeArea()

            // The parts that follow the live picture are views of their own: they redraw about 20
            // times a second, and the rest of this screen (menus, the result card) must not.
            if showBodyLines {
                LiveBodyLines(session: session)
            }
            if lastSwing == nil || replay == nil {
                LiveSetupZone(session: session)
            }

            VStack(spacing: 12) {
                topBar
                statusChip
                LiveSetupChecks(session: session, coaching: headphones && headphoneCoach)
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
            ScreenAwake.hold()
            screenHeld = true
            PhoneWatchLink.shared.sendClub(club)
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
        .task {
            // Twice a second is plenty: nothing here is said until it has lasted seconds.
            UIDevice.current.isBatteryMonitoringEnabled = true
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                mind()
            }
        }
        // Things that go wrong are said aloud: the phone is propped up out of reading distance.
        .onChange(of: session.missedStarts) { _, _ in
            if voice != .never { speaker.say("Missed the start of that swing.") }
        }
        .onChange(of: session.errorMessage) { _, message in
            if message != nil, voice != .never { speaker.say("Something is wrong with the camera. Check the phone.") }
        }
        // From the Apple Watch: a club change is said back, so it is known to have taken
        // without a look at the phone, and "End" on the wrist ends the session here too.
        .onChange(of: PhoneWatchLink.shared.clubChanges) { _, _ in
            let chosen = UserDefaults.standard.string(forKey: "defaultClub") ?? club
            if voice != .never, !showSummary { speaker.say(Clubs.spoken(chosen)) }
        }
        .onChange(of: PhoneWatchLink.shared.endRequests) { _, _ in
            endSession(fromWatch: true)
        }
        .onChange(of: club) { _, new in
            PhoneWatchLink.shared.sendClub(new)
        }
        .sheet(isPresented: $showSummary, onDismiss: { dismiss() }) {
            SessionSummarySheet(summary: SessionSummary.make(swings: sessionMetrics, baseline: baseline)) {
                showSummary = false
            }
        }
        .onDisappear {
            letScreenSleep()
            UIDevice.current.isBatteryMonitoringEnabled = false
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
                        // Chosen by hand: a rest ending must not put the old speed back.
                        fpsBeforeRest = nil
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
                Text(statusText)
                    .font(.subheadline.bold())
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .foregroundStyle(.white)
        }
    }

    private var statusText: String {
        if processing { return "Measuring your swing…" }
        if let notice = session.notice { return notice }
        // "Starting camera…" or "Paused": said as it is, not hidden behind "Step into frame".
        if !session.cameraLive { return session.status }
        return session.bodyVisible ? session.status : "Step into frame — whole body visible"
    }

    // MARK: Minding the setup and the phone

    /// The phone is propped up out of reading distance, so what its screen would say about the
    /// setup is spoken, and a phone getting hot is slowed down before it takes the camera away.
    private func mind() {
        guard !ended else { return }
        // The wall clock, not time since the phone started: Apple asks apps to declare a reason
        // for reading that one, and a clock change mid-session does no harm here.
        let now = Date().timeIntervalSinceReferenceDate
        // Nobody about: rest (a cooler phone, less battery), carry on when they are back, and
        // after a long absence end the session and keep its summary.
        // While a call or another app has the camera nobody can be seen, and that is the phone
        // being away, not the golfer: the step is left out, and the rest clock skips the time
        // as it does for time spent in the background.
        let action = session.cameraAway ? nil : rest.step(someoneInView: session.liveFrame != nil, swinging: processing, t: now)
        switch action {
        case .rest?:
            Diagnostics.note("Range: resting, nobody in the picture for \(Int(SessionRest.restAfter / 60)) minutes")
            let current = session.activeFPS > 0 ? session.activeFPS : fps
            // A camera that is refused or has stopped is left alone: changing its speed would
            // wipe the message saying so.
            if current > PhoneCare.coolFPS, session.cameraLive, session.errorMessage == nil {
                fpsBeforeRest = current
                session.changeFPS(PhoneCare.coolFPS)
            }
            session.notice = Self.restingText
        case .wake?:
            Diagnostics.note("Range: back from a rest")
            if let back = fpsBeforeRest, !heatLimited, session.errorMessage == nil { session.changeFPS(back) }
            fpsBeforeRest = nil
            if session.notice == Self.restingText { session.notice = nil }
            minder.rested()
        case .end?:
            Diagnostics.note("Range: ended by itself after \(count) swings")
            endSession(byItself: true)
            return
        case nil:
            break
        }
        var freeGB: Double?
        if now - lastSpaceCheck > 30 {
            lastSpaceCheck = now
            freeGB = VideoStore.freeGB()
        }
        let heat: PhoneCare.Heat
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: heat = .fine
        case .fair: heat = .warm
        case .serious: heat = .hot
        case .critical: heat = .tooHot
        @unknown default: heat = .fine
        }
        let device = UIDevice.current
        let level = Double(device.batteryLevel)     // below zero when the phone doesn't report it
        let charging = device.batteryState == .charging || device.batteryState == .full
        // While resting the camera is already at normal speed; what matters to a hot phone is
        // the speed it would go back to.
        let active = session.activeFPS > 0 ? session.activeFPS : fps
        let advice = care.step(heat: heat, battery: level >= 0 ? level : nil, charging: charging,
                               fps: fpsBeforeRest ?? active, freeGB: freeGB)
        if let event = advice.event { Diagnostics.note("Range: phone \(event)") }
        if let slower = advice.fps {
            // For this session only: the golfer's own choice of speed is kept for next time.
            heatLimited = true
            if slower != active { session.changeFPS(slower) }
            let text = "Phone is hot: recording at \(slower) fps"
            session.notice = text
            Task {
                try? await Task.sleep(for: .seconds(8))
                if session.notice == text { session.notice = nil }
            }
        }
        guard voice != .never else { return }
        if let line = advice.say {
            speaker.say(line)
            return
        }
        let frame = session.liveFrame
        let hips = [Joint.leftHip, .rightHip, .root].compactMap { frame?.point($0) }
        let spot: (x: Double, y: Double)? = hips.isEmpty ? nil : (x: hips.map { Double($0.x) }.reduce(0, +) / Double(hips.count),
                                         y: hips.map { Double($0.y) }.reduce(0, +) / Double(hips.count))
        let look = RangeMinder.Look(framing: SetupGuide.framing(frame), spot: spot, steady: session.steady,
                                    leaning: SetupGuide.message(side: session.leanSide, back: session.leanBack) != nil,
                                    lightOK: session.lightOK, cameraLive: session.cameraLive && session.errorMessage == nil,
                                    busy: processing || speaker.isSpeaking)
        if let line = minder.step(look, t: now) {
            Diagnostics.note("Range: setup said \(minder.lastSaid ?? "something")")
            speaker.say(line)
        }
    }

    // MARK: Processing clips one at a time

    private func enqueue(_ url: URL) {
        // The club is the one in hand now, not the one chosen by the time measuring gets to it.
        pending.append((url: url, club: club, faceOn: cameraAngle == "faceOn", camera: session.ballCamera))
        guard !processing else { return }
        processing = true
        Task {
            while !pending.isEmpty {
                let next = pending.removeFirst()
                // One clip that couldn't be saved shouldn't leave its message up all session.
                importer.errorMessage = nil
                if let swing = await importer.importVideo(from: next.url, club: next.club, leftHanded: leftHanded,
                                                          faceOn: next.faceOn,
                                                          discardsPracticeSwings: onlyShots, camera: next.camera,
                                                          context: context) {
                    if onlyShots, swing.metrics?.ballStruck == false {
                        // No strike heard: a practice swing. Don't keep it.
                        VideoStore.delete(swing.videoFileName)
                        context.delete(swing)
                        skipped += 1
                        if voice == .always, !ended { speaker.say("Practice swing, not saved.") }
                    } else {
                        count += 1
                        sessionMetrics.append(swing.metrics ?? SwingMetrics())
                        // After "End" the swing still counts, but nothing is shown or said about
                        // it by itself: the summary is next, and must not be talked over.
                        if ended { lastSwing = swing } else { showReplay(of: swing) }
                    }
                }
            }
            processing = false
            if ended { conclude() }
        }
    }

    /// The summary waits until you close the session, so nothing interrupts you between shots.
    private static let restingText = "Resting. Step back in to carry on."

    /// The screen is kept on for the session. Let go exactly once, however the session ends.
    private func letScreenSleep() {
        guard screenHeld else { return }
        screenHeld = false
        ScreenAwake.release()
    }

    /// `byItself`: the session ended after a long absence, so nothing is said and the phone is
    /// allowed to lock. `fromWatch`: "End" was pressed on the wrist, so the summary is spoken.
    private func endSession(byItself: Bool = false, fromWatch: Bool = false) {
        guard !ended else {
            // Pressed again on the phone while the last swing is still being measured: not made
            // to wait. That swing is still saved; it is just not in the summary.
            if !byItself, !fromWatch, !concluded {
                Diagnostics.note("Range: closed without waiting for the last swing")
                conclude()
            }
            return
        }
        ended = true
        glanceTask?.cancel()
        // Heard without walking to the phone: when ended from the wrist, or privately
        // through headphones. Never to an empty bay.
        headphones = Speaker.headphonesConnected
        speakSummary = !byItself && voice != .never && (fromWatch || (headphones && headphoneCoach))
        if processing {
            // The last swing is still being measured. The camera stops now; the summary waits
            // for that swing, so it is counted and its result does not cut the summary off.
            Diagnostics.note("Range: ended while a swing was being measured; the summary waits for it")
            session.stop(keepSound: speakSummary)
            replay?.teardown()
            replay = nil
            session.notice = "Measuring the last swing…"
            return
        }
        conclude()
    }

    /// The end of the session once every swing has been measured: the watch is told, and the
    /// summary is shown (and spoken when asked for).
    private func conclude() {
        guard !concluded else { return }
        concluded = true
        let summary = SessionSummary.make(swings: sessionMetrics, baseline: baseline)
        // The watch stops with the phone and shows how it went.
        PhoneWatchLink.shared.sendEnded(headline: sessionMetrics.count >= 2 ? summary.headline : "", swings: count)
        if sessionMetrics.count >= 2 {
            session.stop(keepSound: speakSummary)
            session.notice = nil
            replay?.teardown()
            replay = nil
            showSummary = true
            if speakSummary { speaker.say(summary.spoken) }
            // The camera is off: the phone may dim and lock as it normally would.
            letScreenSleep()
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
        controller.setRate(0.25)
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
        headphones = Speaker.headphonesConnected
        let coaching = headphoneCoach && headphones
        if let m = swing.metrics {
            // One place decides what is shown and said, so the written run-through of a
            // session (Docs/session-script.md) is what the app does.
            let call = SessionScript.call(for: m, choice: choice, recent: recent, baseline: baseline,
                                          voice: voice, coaching: coaching)
            cardFocus = call.focus
            cardNote = call.note
            if let line = call.spoken { speaker.say(line) }
        } else {
            if case .area(let chosen) = choice {
                cardFocus = chosen.resolved(recent: recent)
            } else {
                cardFocus = FocusArea.mostCommonFault(in: recent)
            }
            cardNote = nil
            if coaching || voice != .never, swing.poseData == nil, !saidLimit {
                // Said once a session, not after every swing.
                saidLimit = true
                speaker.say("Saved for replay. Free analyses are used up this month.")
            }
        }
        // Send the verdict to the Apple Watch, if one is listening.
        if let m = swing.metrics {
            let top = m.scorecard(focus: cardFocus).headline
            PhoneWatchLink.shared.sendVerdict(headline: top?.headline ?? (m.tempoRatio == nil ? "No swing found" : (m.pictureMoved ? "Picture moved" : "Swing saved")),
                                              value: top?.value ?? "", severity: top?.severity)
        }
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
            if metrics?.pictureMoved == true { return "Picture moved" }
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

// MARK: Parts that follow the live picture

/// Body lines drawn over the live camera picture, updated about 20 times a second.
private struct LiveBodyLines: View {
    let session: RangeSession

    var body: some View {
        if let frame = session.liveFrame {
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
    }
}

/// Where to stand, shown only until the golfer is framed well.
private struct LiveSetupZone: View {
    let session: RangeSession

    var body: some View {
        if SetupGuide.framing(session.liveFrame) != .good {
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
    }
}

/// The setup checks shown before and between swings: body in the picture, phone steady and
/// upright, enough light, sound on.
private struct LiveSetupChecks: View {
    let session: RangeSession
    /// Headphones are in and spoken coaching is on.
    let coaching: Bool

    var body: some View {
        let framing = SetupGuide.framing(session.liveFrame)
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
                if coaching {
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

    var isSpeaking: Bool { synthesizer.isSpeaking }

    func say(_ text: String) {
        guard !text.isEmpty else { return }
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.5
        // The lines are in English: read by another language's voice they come out garbled.
        // The golfer's own kind of English is used when the phone is set to one.
        let own = Locale.preferredLanguages.first { $0.hasPrefix("en") }
        utterance.voice = AVSpeechSynthesisVoice(language: own ?? "en-US")
        synthesizer.speak(utterance)
    }
}

/// The short "got it" sound when a swing is caught. The phone's own tick follows the
/// ring/silent switch, so on a silenced phone a caught swing and a missed one would sound the
/// same: nothing. This one is played the way the voice is, which is heard on silent.
/// Only ever used from the main thread.
enum GotItTick {
    /// Seven hundredths of a second of a tone that fades out, made here so no sound file is needed.
    private static let player: AVAudioPlayer? = {
        let rate = 44_100
        let count = rate * 7 / 100
        var samples = Data(capacity: count * 2)
        for i in 0..<count {
            let fade = 1 - Double(i) / Double(count)
            let value = Int16(sin(2 * Double.pi * 1_000 * Double(i) / Double(rate)) * fade * 0.6 * 32_767)
            samples.append(UInt8(truncatingIfNeeded: value))
            samples.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        func bytes(_ value: Int, _ length: Int) -> [UInt8] {
            (0..<length).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        // The plainest kind of sound file: one channel, 16 bits.
        var file = Data()
        file.append(contentsOf: Array("RIFF".utf8) + bytes(36 + samples.count, 4) + Array("WAVE".utf8))
        file.append(contentsOf: Array("fmt ".utf8) + bytes(16, 4) + bytes(1, 2) + bytes(1, 2))
        file.append(contentsOf: bytes(rate, 4) + bytes(rate * 2, 4) + bytes(2, 2) + bytes(16, 2))
        file.append(contentsOf: Array("data".utf8) + bytes(samples.count, 4))
        file.append(samples)
        let made = try? AVAudioPlayer(data: file, fileTypeHint: AVFileType.wav.rawValue)
        made?.prepareToPlay()
        if made == nil { Diagnostics.note("Range: the tick could not be made, using the phone's own") }
        return made
    }()

    static func play() {
        if let player {
            player.currentTime = 0
            if player.play() { return }
        }
        AudioServicesPlaySystemSound(1057)
    }
}
