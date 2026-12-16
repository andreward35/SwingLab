import Foundation
import AVFoundation
import Vision
import CoreML
import CoreGraphics
import ImageIO

/// Finds the clubhead with a trained Core ML model, when the app has one.
///
/// No model ships yet. Once one is trained on labelled swing frames, adding
/// `ClubheadDetector.mlmodel` to the SwingLab folder is enough: Xcode compiles it into the
/// app, `bundled()` finds it, and `ClubTracker` uses it in place of the motion-based guess.
final class ClubDetector {

    struct Hit {
        var x: Double           // normalised, top-left origin, in the upright picture
        var y: Double
        var confidence: Double
    }

    private let request: VNCoreMLRequest

    init(compiledModelURL: URL) throws {
        let model = try MLModel(contentsOf: compiledModelURL)
        request = VNCoreMLRequest(model: try VNCoreMLModel(for: model))
        request.imageCropAndScaleOption = .scaleFill
    }

    /// The detector built into the app, if a model has been added.
    static func bundled() -> ClubDetector? {
        guard let url = Bundle.main.url(forResource: "ClubheadDetector", withExtension: "mlmodelc") else { return nil }
        return try? ClubDetector(compiledModelURL: url)
    }

    /// Loads a freshly trained `.mlmodel` file (used by the cloud tools).
    static func load(modelAt url: URL) async throws -> ClubDetector {
        let compiled = try await MLModel.compileModel(at: url)
        return try ClubDetector(compiledModelURL: compiled)
    }

    private func hits(from handler: VNImageRequestHandler) -> [Hit] {
        try? handler.perform([request])
        let observations = (request.results as? [VNRecognizedObjectObservation]) ?? []
        return observations.compactMap { observation in
            guard observation.labels.first?.identifier == "clubhead" else { return nil }
            let box = observation.boundingBox      // normalised, origin at the bottom-left
            return Hit(x: Double(box.midX), y: 1 - Double(box.midY), confidence: Double(observation.confidence))
        }
    }

    func detect(in image: CGImage) -> [Hit] {
        hits(from: VNImageRequestHandler(cgImage: image, options: [:]))
    }

    /// Follows the clubhead through the swing and returns it in the same form the motion tracker uses.
    func track(url: URL, pose: PoseTrack, metrics: SwingMetrics,
               progress: (@Sendable (Double) -> Void)? = nil) async throws -> ClubTrack? {
        guard let address = metrics.addressTime, let impact = metrics.impactTime, impact > address else { return nil }
        let pad = max(0.1, (impact - address) * 0.15)
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { return nil }
        let duration = try await asset.load(.duration).seconds
        let orientation = PoseExtractor.imageOrientation(for: try await videoTrack.load(.preferredTransform))
        let start = max(0, address - pad)
        let end = min(duration, impact + pad)
        guard end > start else { return nil }

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                       end: CMTime(seconds: end, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        let aspect = pose.aspect
        var frames: [ClubFrame] = []
        var lastTime = -Double.infinity

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard t.isFinite, t - lastTime >= 0.9 / 60, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            lastTime = t
            progress?(min(1, (t - start) / (end - start)))

            guard let body = pose.frame(nearest: t), abs(body.t - t) < 0.05 else { continue }
            let lw = body.point(.leftWrist), rw = body.point(.rightWrist)
            let hands: CGPoint
            if let lw, let rw { hands = CGPoint(x: (lw.x + rw.x) / 2, y: (lw.y + rw.y) / 2) }
            else if let one = lw ?? rw { hands = one } else { continue }

            var found: [Hit] = []
            autoreleasepool {
                found = hits(from: VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation, options: [:]))
            }
            // A clubhead can't be on top of the hands or further away than any club reaches.
            let plausible = found.filter { hit in
                let d = hypot((hit.x - Double(hands.x)) * aspect, hit.y - Double(hands.y))
                return d > 0.05 && d < 0.75
            }
            guard let best = plausible.max(by: { $0.confidence < $1.confidence }) else { continue }
            let dx = (best.x - Double(hands.x)) * aspect
            let dy = best.y - Double(hands.y)
            var angle = atan2(dy, dx) * 180 / .pi
            if angle < 0 { angle += 360 }
            frames.append(ClubFrame(t: t, hx: Double(hands.x), hy: Double(hands.y),
                                    angle: angle, length: hypot(dx, dy), conf: best.confidence))
        }
        return frames.count >= 8 ? ClubTrack(aspect: aspect, frames: frames, headSeen: true) : nil
    }
}
