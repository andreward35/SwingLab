import SwiftUI
import SwiftData
import AVFoundation
import Vision
import AudioToolbox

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

    private func ui(_ block: @escaping () -> Void) {
        DispatchQueue.main.async(execute: block)
    }

    // MARK: Control

    func start(targetFPS: Int) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                self.ui { self.errorMessage = "Camera access is off. Turn it on in Settings > SwingLab." }
                return
            }
            self.queue.async {
                do {
                    try self.configure(targetFPS: targetFPS)
                    if !self.session.isRunning { self.session.startRunning() }
                    self.running = true
                    self.beginRecording()
                } catch {
                    let message = error.localizedDescription
                    self.ui { self.errorMessage = message }
                }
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
        }
        ui {
            self.activeFPS = shown
            self.videoAspect = aspect
        }
    }

    private func beginRecording() {
        guard running, !movieOutput.isRecording else { return }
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
        guard t.isFinite, t - lastPoseTime >= 1.0 / 20.0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastPoseTime = t

        // The sensor delivers landscape frames; `.right` tells Vision the phone is upright.
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        try? handler.perform([poseRequest])

        // Publish the whole skeleton so the screen can draw it over the live camera picture.
        let live = PoseExtractor.bestBody(in: poseRequest.results ?? []).map { PoseFrame(t: t, joints: $0) }
        ui { self.liveFrame = live }

        var best: (hands: Double, shoulders: Double, hips: Double)?
        var bestSize = 0.0
        for observation in poseRequest.results ?? [] {
            guard let points = try? observation.recognizedPoints(.all) else { continue }
            func y(_ names: [VNHumanBodyPoseObservation.JointName]) -> Double? {
                let ys = names.compactMap { name -> Double? in
                    guard let p = points[name], p.confidence > 0.15 else { return nil }
                    return 1.0 - Double(p.location.y)
                }
                return ys.isEmpty ? nil : ys.reduce(0, +) / Double(ys.count)
            }
            guard let hands = y([.leftWrist, .rightWrist]),
                  let shoulders = y([.leftShoulder, .rightShoulder]),
                  let hips = y([.leftHip, .rightHip]) else { continue }
            let size = hips - shoulders
            if size > bestSize {
                bestSize = size
                best = (hands, shoulders, hips)
            }
        }

        let visible = best != nil && bestSize > 0.05
        if visible != lastBodyVisible {
            lastBodyVisible = visible
            ui { self.bodyVisible = visible }
        }

        if let best, visible {
            let torso = bestSize
            let low = best.hands > best.hips - 0.15 * torso
            let high = best.hands < best.shoulders + 0.3 * torso
            step(low: low, high: high, t: t)
        }

        // Throw away idle footage so the file never gets large.
        if !stopping, movieOutput.isRecording, movieOutput.recordedDuration.seconds > 20 {
            switch phase {
            case .waiting, .ready:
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
                pendingSpan = (t - first) + 2.5         // keep 2.5 s before the hands reached the top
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

        queue.async {
            let span = self.pendingSpan
            let discard = self.discard
            self.pendingSpan = nil

            if failed {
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

/// Prop the phone up, hit balls, and every swing is clipped, measured and replayed in slow motion.
struct RangeModeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @AppStorage("leftHanded") private var leftHanded = false
    @AppStorage("defaultClub") private var club = "7 Iron"
    @AppStorage("rangeFPS") private var fps = 240
    @AppStorage("rangeBodyLines") private var showBodyLines = true
    @AppStorage("cameraAngle") private var cameraAngle = "dtl"

    @State private var session = RangeSession()
    @State private var importer = SwingImporter()
    @State private var pending: [URL] = []
    @State private var processing = false
    @State private var count = 0
    @State private var lastSwing: Swing?
    @State private var replay: PlayerController?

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

            VStack(spacing: 12) {
                topBar
                statusChip
                HStack {
                    Spacer()
                    Button { showBodyLines.toggle() } label: {
                        chip(showBodyLines ? "Body lines on" : "Body lines off")
                    }
                    .foregroundStyle(.white)
                }
                Spacer()
                if let lastSwing, let replay {
                    replayCard(lastSwing, replay)
                }
            }
            .padding()
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            session.onClip = { url in enqueue(url) }
            session.start(targetFPS: fps)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            session.stop()
            replay?.teardown()
        }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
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
                .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
        } else {
            HStack(spacing: 8) {
                Circle()
                    .fill(session.bodyVisible ? Color.green : Color.orange)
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

    private func replayCard(_ swing: Swing, _ replay: PlayerController) -> some View {
        let metrics = swing.metrics
        let headline = metrics?.findings.first { $0.severity == .fault }
            ?? metrics?.findings.first { $0.severity == .watch }

        return VStack(alignment: .leading, spacing: 6) {
            PlayerLayerView(player: replay.player)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack {
                if let ratio = metrics?.tempoRatio {
                    Text(String(format: "Tempo %.1f:1", ratio)).font(.subheadline.bold().monospacedDigit())
                }
                Spacer()
                Button("Hide") {
                    replay.teardown()
                    self.replay = nil
                    lastSwing = nil
                }
                .font(.subheadline)
            }
            if let headline {
                Text(headline.title).font(.subheadline).foregroundStyle(.orange)
            } else if metrics?.tempoRatio != nil {
                Text("No faults flagged").font(.subheadline).foregroundStyle(.green)
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(.white)
        .id(swing.id)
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
                    count += 1
                    showReplay(of: swing)
                }
            }
            processing = false
        }
    }

    private func showReplay(of swing: Swing) {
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
}
