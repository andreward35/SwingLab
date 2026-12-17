import Foundation
import AVFoundation
import Vision
import ImageIO

enum PoseExtractorError: LocalizedError {
    case noVideoTrack
    case readerFailed(String)
    case trackingFailed(Int, Int)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "That file has no video track."
        case .readerFailed(let why): return "Couldn't read the video: \(why)"
        case .trackingFailed(let failed, let tried):
            return "Body tracking stopped working on \(failed) of \(tried) pictures. Keep the app open while it measures, then try again."
        }
    }
}

/// Runs Apple's on-device body-pose model over a video and returns the joint positions over time.
enum PoseExtractor {

    /// The golfer's joints through the clip. Everybody in the picture is tracked, then
    /// `PersonPicker` decides which of them is the golfer.
    static func extract(url: URL,
                        targetFPS: Double = 60,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> PoseTrack {
        let crowd = try await extractCrowd(url: url, targetFPS: targetFPS, progress: progress)
        return PoseTrack(aspect: crowd.aspect, frames: PersonPicker.pick(crowd.frames, aspect: crowd.aspect))
    }

    /// Every person in every frame, before anyone is chosen.
    static func extractCrowd(url: URL,
                             targetFPS: Double = 60,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> (aspect: Double, frames: [CrowdFrame]) {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw PoseExtractorError.noVideoTrack
        }
        let duration = try await asset.load(.duration).seconds
        let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
        let orientation = imageOrientation(for: transform)
        let upright = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let aspect = upright.height == 0 ? 9.0 / 16.0 : Double(abs(upright.width) / abs(upright.height))

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        // A track the phone can't decode can't be added; adding it anyway stops the app.
        guard reader.canAdd(output) else { throw PoseExtractorError.readerFailed("this kind of video can't be decoded") }
        reader.add(output)
        guard reader.startReading() else {
            throw PoseExtractorError.readerFailed(reader.error?.localizedDescription ?? "unknown error")
        }

        let minInterval = (1.0 / targetFPS) * 0.9
        var lastTime = -Double.infinity
        var lastReported = 0.0
        var frames: [CrowdFrame] = []
        var tried = 0, failed = 0
        let request = VNDetectHumanBodyPoseRequest()

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard t.isFinite, t - lastTime >= minInterval,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            lastTime = t

            autoreleasepool {
                let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
                // Only a pass that worked counts: after a failed one the request may still hold
                // the bodies from the picture before.
                tried += 1
                guard (try? handler.perform([request])) != nil else {
                    failed += 1
                    return
                }
                let seen = bodies(in: request.results ?? [])
                if !seen.isEmpty { frames.append(CrowdFrame(t: t, bodies: seen)) }
            }

            if duration > 0 {
                let p = min(1, t / duration)
                if p - lastReported >= 0.01 {
                    lastReported = p
                    progress(p)
                }
            }
        }

        if reader.status == .failed {
            throw PoseExtractorError.readerFailed(reader.error?.localizedDescription ?? "unknown error")
        }
        // Tracking that failed on much of the clip (the app sent to the background, for one)
        // would otherwise be saved as a whole swing with a hole in it.
        if failed >= 10, failed * 5 > tried {
            throw PoseExtractorError.trackingFailed(failed, tried)
        }
        frames.sort { $0.t < $1.t }
        progress(1)
        return (aspect, frames)
    }

    /// The joints of every person the tracker found in one picture, biggest first (at most five).
    static func bodies(in observations: [VNHumanBodyPoseObservation]) -> [[String: JointPoint]] {
        var found: [(height: Double, joints: [String: JointPoint])] = []
        for obs in observations {
            guard let points = try? obs.recognizedPoints(.all) else { continue }
            var joints: [String: JointPoint] = [:]
            var minY = 1.0
            var maxY = 0.0
            for (name, joint) in mapping {
                guard let p = points[name], p.confidence > 0.05 else { continue }
                let y = 1.0 - Double(p.location.y)      // flip to a top-left origin
                joints[joint.rawValue] = JointPoint(x: Double(p.location.x), y: y, c: Double(p.confidence))
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
            if joints.count >= 6, maxY > minY { found.append((maxY - minY, joints)) }
        }
        return found.sorted { $0.height > $1.height }.prefix(5).map { $0.joints }
    }

    private static let mapping: [(VNHumanBodyPoseObservation.JointName, Joint)] = [
        (.nose, .nose), (.neck, .neck),
        (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow), (.rightElbow, .rightElbow),
        (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
        (.leftHip, .leftHip), (.rightHip, .rightHip), (.root, .root),
        (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
        (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle)
    ]

    /// How many quarter turns clockwise a stored picture needs to stand upright: 0 none,
    /// 1 portrait, 2 upside down, 3 portrait the other way. Numbers are compared loosely,
    /// because videos from other phones and editing apps carry rotations that are not exact.
    static func quarterTurns(for t: CGAffineTransform) -> Int {
        func near(_ value: CGFloat, _ target: CGFloat) -> Bool { abs(value - target) < 0.05 }
        if near(t.a, 0), near(t.d, 0) {
            if near(t.b, 1), near(t.c, -1) { return 1 }
            if near(t.b, -1), near(t.c, 1) { return 3 }
        }
        if near(t.a, -1), near(t.d, -1), near(t.b, 0), near(t.c, 0) { return 2 }
        return 0
    }

    static func imageOrientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        switch quarterTurns(for: t) {
        case 1: return .right      // portrait
        case 3: return .left       // portrait, upside down
        case 2: return .down       // landscape, flipped
        default: return .up
        }
    }
}
