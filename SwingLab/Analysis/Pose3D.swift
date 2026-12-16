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

    /// Sample times for the 3D model: sparse through the backswing, dense through the downswing,
    /// where the order of peak speeds is decided in a few hundredths of a second.
    static func sampleTimes(address: Double, top: Double, impact: Double) -> [Double] {
        var times: [Double] = []
        for k in 0..<24 { times.append(address + (top - address) * Double(k) / 24) }
        for k in 0..<40 { times.append(top + (impact - top) * Double(k) / 40) }
        let after = (impact - top) * 1.5
        for k in 0...14 { times.append(impact + after * Double(k) / 14) }
        return times
    }

    /// A small picture drawn up so its longer side is `longSide`, or the picture itself when it
    /// is already that big. Used by the 3D check on the small reference clips.
    static func enlarged(_ image: CGImage, longSide: Int) -> CGImage {
        let width = image.width, height = image.height
        guard min(width, height) > 0, max(width, height) < longSide else { return image }
        let scale = Double(longSide) / Double(max(width, height))
        let newWidth = Int((Double(width) * scale).rounded()), newHeight = Int((Double(height) * scale).rounded())
        guard let context = CGContext(data: nil, width: newWidth, height: newHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        return context.makeImage() ?? image
    }

    /// `enlargeTo`: draw pictures smaller than this up to it before looking for the body (nil
    /// leaves them as they are, which is what the app does).
    static func extract(url: URL, times requested: [Double], enlargeTo: Int? = nil,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> Pose3DTrack {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let times = requested.filter { $0 >= 0 && $0 <= duration - 0.02 }
        guard times.count >= 10 else { return Pose3DTrack(frames: []) }
        let count = times.count

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: 1.0 / 480.0, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        generator.maximumSize = CGSize(width: 960, height: 960)

        let request = VNDetectHumanBodyPose3DRequest()
        var frames: [Pose3DFrame] = []
        var unreadable = 0

        for k in 0..<count {
            try Task.checkCancellation()
            let time = times[k]
            guard let result = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)) else {
                // A few pictures may fail; many means the clip stopped being readable (the phone
                // locked, say), and half a model must not be kept as if it were the whole swing.
                unreadable += 1
                if unreadable > max(3, count / 10) {
                    throw PoseExtractorError.readerFailed("the clip could not be read all the way through")
                }
                continue
            }
            let picture = enlargeTo.map { enlarged(result.image, longSide: $0) } ?? result.image
            let handler = VNImageRequestHandler(cgImage: picture, options: [:])
            guard (try? handler.perform([request])) != nil else { continue }
            if let observation = request.results?.first {
                var out: [String: [Float]] = [:]
                // Each joint as the camera sees it, measured from the hips. A joint's own
                // `position` is no use for turn by itself: it is in the hips' own frame, with the
                // hips always lying along x, so the pelvis never appears to turn. (Found on the
                // first real phone clips: pelvis turn read 0 degrees at every moment.) The
                // request's `cameraRelativePosition` only moves that frame, it does not turn it;
                // the turn is in the camera matrix and is applied here.
                let matrix = observation.cameraOriginMatrix
                let turn: [[Float]] = [
                    [matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z],
                    [matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z],
                    [matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z]
                ]
                for (name, key) in joints {
                    guard let point = try? observation.recognizedPoint(name) else { continue }
                    let own = point.position.columns.3
                    if let seen = Pose3DFrame.seenByCamera([own.x, own.y, own.z], turn: turn) {
                        out[key] = seen
                    }
                }
                // Kept head-up whichever way the camera's own axes point: a half turn about
                // the sideways axis, which leaves left and right as they were.
                if let head = out["centerHead"] ?? out["centerShoulder"], head[1] < 0 {
                    for (key, v) in out { out[key] = [v[0], -v[1], -v[2]] }
                }
                if out.count >= 10 {
                    let place = matrix.columns.3
                    frames.append(Pose3DFrame(t: result.actualTime.seconds, joints: out,
                                              hips: [place.x, place.y, place.z]))
                }
            }
            progress(Double(k + 1) / Double(count))
        }
        // Drop repeats (two requested times landing on the same video frame).
        var unique: [Pose3DFrame] = []
        for frame in frames.sorted(by: { $0.t < $1.t }) {
            if let last = unique.last, frame.t - last.t < 1e-4 { continue }
            unique.append(frame)
        }
        return Pose3DTrack(frames: unique)
    }
}
