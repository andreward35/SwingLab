import Foundation
import AVFoundation
import Vision
import simd

/// Runs Apple's 3D body-pose model on a spread of frames through the swing.
/// It is much slower than the 2D model, so it runs on demand and the result is saved.
enum Pose3DExtractor {

    static let joints: [(VNHumanBodyPose3DObservation.JointName, String)] = [
        (.root, "root"), (.spine, "spine"), (.centerShoulder, "centerShoulder"),
        (.centerHead, "centerHead"), (.topHead, "topHead"),
        (.leftShoulder, "leftShoulder"), (.rightShoulder, "rightShoulder"),
        (.leftElbow, "leftElbow"), (.rightElbow, "rightElbow"),
        (.leftWrist, "leftWrist"), (.rightWrist, "rightWrist"),
        (.leftHip, "leftHip"), (.rightHip, "rightHip"),
        (.leftKnee, "leftKnee"), (.rightKnee, "rightKnee"),
        (.leftAnkle, "leftAnkle"), (.rightAnkle, "rightAnkle")
    ]

    static let bones: [(String, String)] = [
        ("root", "spine"), ("spine", "centerShoulder"), ("centerShoulder", "centerHead"), ("centerHead", "topHead"),
        ("centerShoulder", "leftShoulder"), ("centerShoulder", "rightShoulder"),
        ("leftShoulder", "leftElbow"), ("leftElbow", "leftWrist"),
        ("rightShoulder", "rightElbow"), ("rightElbow", "rightWrist"),
        ("root", "leftHip"), ("root", "rightHip"),
        ("leftHip", "leftKnee"), ("leftKnee", "leftAnkle"),
        ("rightHip", "rightKnee"), ("rightKnee", "rightAnkle")
    ]

    static func extract(url: URL, from start: Double, to end: Double, count: Int = 72,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> Pose3DTrack {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let s = max(0, start)
        let e = min(duration - 0.02, end)
        guard e > s else { return Pose3DTrack(frames: []) }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: 1.0 / 120.0, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        generator.maximumSize = CGSize(width: 960, height: 960)

        let request = VNDetectHumanBodyPose3DRequest()
        var frames: [Pose3DFrame] = []

        for k in 0..<count {
            try Task.checkCancellation()
            let time = s + (e - s) * Double(k) / Double(max(1, count - 1))
            guard let result = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)) else {
                continue
            }
            let handler = VNImageRequestHandler(cgImage: result.image, options: [:])
            try? handler.perform([request])
            if let observation = request.results?.first {
                var out: [String: [Float]] = [:]
                for (name, key) in joints {
                    if let point = try? observation.recognizedPoint(name) {
                        let c = point.position.columns.3
                        out[key] = [c.x, c.y, c.z]
                    }
                }
                if out.count >= 10 {
                    frames.append(Pose3DFrame(t: result.actualTime.seconds, joints: out))
                }
            }
            progress(Double(k + 1) / Double(count))
        }
        return Pose3DTrack(frames: frames)
    }
}
