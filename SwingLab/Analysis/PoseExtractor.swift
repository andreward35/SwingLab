import Foundation
import AVFoundation
import Vision
import ImageIO

enum PoseExtractorError: LocalizedError {
    case noVideoTrack
    case readerFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "That file has no video track."
        case .readerFailed(let why): return "Couldn't read the video: \(why)"
        }
    }
}

/// Runs Apple's on-device body-pose model over a video and returns the joint positions over time.
enum PoseExtractor {

    static func extract(url: URL,
                        targetFPS: Double = 60,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> PoseTrack {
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
        reader.add(output)
        guard reader.startReading() else {
            throw PoseExtractorError.readerFailed(reader.error?.localizedDescription ?? "unknown error")
        }

        let minInterval = (1.0 / targetFPS) * 0.9
        var lastTime = -Double.infinity
        var lastReported = 0.0
        var frames: [PoseFrame] = []
        let request = VNDetectHumanBodyPoseRequest()

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard t.isFinite, t - lastTime >= minInterval,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            lastTime = t

            autoreleasepool {
                let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
                try? handler.perform([request])
                if let joints = bestBody(in: request.results ?? []) {
                    frames.append(PoseFrame(t: t, joints: joints))
                }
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
        frames.sort { $0.t < $1.t }
        progress(1)
        return PoseTrack(aspect: aspect, frames: frames)
    }

    /// Picks the largest person in frame (the golfer, not someone in the next bay).
    private static func bestBody(in observations: [VNHumanBodyPoseObservation]) -> [String: JointPoint]? {
        var best: [String: JointPoint]?
        var bestHeight = 0.0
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
            let height = maxY - minY
            if joints.count >= 6, height > bestHeight {
                bestHeight = height
                best = joints
            }
        }
        return best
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

    private static func imageOrientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        if t.a == 0, t.b == 1, t.c == -1, t.d == 0 { return .right }   // portrait
        if t.a == 0, t.b == -1, t.c == 1, t.d == 0 { return .left }    // portrait, upside down
        if t.a == -1, t.d == -1 { return .down }                       // landscape, flipped
        return .up
    }
}
