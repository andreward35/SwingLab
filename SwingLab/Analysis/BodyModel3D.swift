import Foundation
import AVFoundation
import CoreML
import CoreGraphics
import CoreVideo

/// The second 3D body model: MediaPipe's pose model (Google, Apache 2.0), rewritten in Core ML
/// and kept in the app as `PoseLandmarks` (`Tools/bodymodel/convert.py` made it, and a cloud
/// Mac checked the copy against the original). It runs on the phone like everything else.
///
/// Unlike the phone's own 3D model it sees the chest turn further than the hips. It needs to
/// be shown the golfer in a square, upright: the 2D tracking says where. It reads a swing well
/// only when the swing looks right-handed, so a left-hander's square is flipped side to side
/// on the way in and the answer flipped back (`BodyModelMaths.read`).
enum BodyModel3D {

    enum Failure: Error {
        case noModel
        case noPicture
    }

    /// Where the model is, when it is not in the app itself (the command-line tools).
    static var packageURL: URL?

    private static let lock = NSLock()
    private static var loaded: MLModel?

    /// Whether the model came with the app.
    static var isAvailable: Bool {
        packageURL != nil
            || Bundle.main.url(forResource: "PoseLandmarks", withExtension: "mlmodelc") != nil
            || Bundle.main.url(forResource: "PoseLandmarks", withExtension: "mlpackage") != nil
    }

    static func model() throws -> MLModel {
        lock.lock()
        defer { lock.unlock() }
        if let loaded { return loaded }
        let settings = MLModelConfiguration()
        // Whole-number sums only: the copy that works in half-size numbers (the Neural
        // Engine's kind) put joints up to ten pixels from the original's.
        settings.computeUnits = .cpuAndGPU
        let made: MLModel
        if let compiled = Bundle.main.url(forResource: "PoseLandmarks", withExtension: "mlmodelc") {
            made = try MLModel(contentsOf: compiled, configuration: settings)
        } else if let package = packageURL ?? Bundle.main.url(forResource: "PoseLandmarks", withExtension: "mlpackage") {
            made = try MLModel(contentsOf: try MLModel.compileModel(at: package), configuration: settings)
        } else {
            throw Failure.noModel
        }
        loaded = made
        return made
    }

    /// The square of the picture the model is to look at, drawn upright at 256 x 256, flipped
    /// side to side when asked. Anything outside the picture is black.
    static func cut(_ image: CGImage, square: BodyModelMaths.Square, flipped: Bool) -> CVPixelBuffer? {
        let side = Int(BodyModelMaths.side)
        var made: CVPixelBuffer?
        let attributes: [CFString: Any] = [kCVPixelBufferCGImageCompatibilityKey: true,
                                           kCVPixelBufferCGBitmapContextCompatibilityKey: true]
        guard CVPixelBufferCreate(kCFAllocatorDefault, side, side, kCVPixelFormatType_32BGRA,
                                  attributes as CFDictionary, &made) == kCVReturnSuccess, let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = .high
        // From here the context counts from its top-left corner, like the square does.
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: 1, y: -1)
        if flipped {
            context.translateBy(x: CGFloat(side), y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        // The square's middle to the context's middle, upright, at the square's scale...
        context.translateBy(x: CGFloat(side) / 2, y: CGFloat(side) / 2)
        context.rotate(by: CGFloat(-square.angle))
        context.scaleBy(x: CGFloat(BodyModelMaths.side / square.size), y: CGFloat(BodyModelMaths.side / square.size))
        context.translateBy(x: CGFloat(-square.cx), y: CGFloat(-square.cy))
        // ...and the picture drawn the right way up in a space that counts downward.
        context.translateBy(x: 0, y: CGFloat(image.height))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return buffer
    }

    private static func numbers(_ array: MLMultiArray?) -> [Float]? {
        guard let array else { return nil }
        var out = [Float](repeating: 0, count: array.count)
        for k in 0..<array.count { out[k] = array[k].floatValue }
        return out
    }

    /// One look at one square.
    static func look(_ model: MLModel, image: CGImage, square: BodyModelMaths.Square, flipped: Bool) -> (reading: BodyModelMaths.Reading, sure: Float)? {
        guard let picture = cut(image, square: square, flipped: flipped),
              let input = try? MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: picture)]),
              let answer = try? model.prediction(from: input),
              let landmarks = numbers(answer.featureValue(for: "landmarks")?.multiArrayValue),
              let world = numbers(answer.featureValue(for: "world")?.multiArrayValue),
              let sure = numbers(answer.featureValue(for: "presence")?.multiArrayValue)?.first,
              let reading = BodyModelMaths.read(landmarks: landmarks, world: world, in: square, flipped: flipped)
        else { return nil }
        return (reading, sure)
    }

    /// The body in 3D at each of `times`. `pose` is the 2D tracking of the same clip, which
    /// says where the golfer is; `leftHanded` has the golfer shown to the model flipped.
    static func extract(url: URL, times requested: [Double], pose: PoseTrack, leftHanded: Bool,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> Pose3DTrack {
        let net = try Self.model()
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let times = requested.filter { $0 >= 0 && $0 <= duration - 0.02 }
        guard times.count >= 10 else { return Pose3DTrack(frames: [], model: Pose3DTrack.secondModel) }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: 1.0 / 480.0, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        generator.maximumSize = CGSize(width: 1280, height: 1280)

        var frames: [Pose3DFrame] = []
        var unreadable = 0
        for (k, time) in times.enumerated() {
            try Task.checkCancellation()
            guard let result = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)) else {
                unreadable += 1
                if unreadable > max(3, times.count / 10) {
                    throw PoseExtractorError.readerFailed("the clip could not be read all the way through")
                }
                continue
            }
            let image = result.image
            let at = result.actualTime.seconds
            // A first look at the square the 2D tracking gives, then a second at the square
            // the model itself asks for, which is the one it was taught on.
            if let joints = pose.frame(nearest: at)?.joints,
               let first = BodyModelMaths.square(around: joints, width: Double(image.width), height: Double(image.height)),
               let rough = look(net, image: image, square: first, flipped: leftHanded), rough.sure > 0.5 {
                var best = rough.reading
                if let own = rough.reading.next, let again = look(net, image: image, square: own, flipped: leftHanded), again.sure > 0.5 {
                    best = again.reading
                }
                let made = BodyModelMaths.joints(best.world)
                if made.count >= 10 {
                    frames.append(Pose3DFrame(t: at, joints: made))
                }
            }
            progress(Double(k + 1) / Double(times.count))
        }
        var unique: [Pose3DFrame] = []
        for frame in frames.sorted(by: { $0.t < $1.t }) {
            if let last = unique.last, frame.t - last.t < 1e-4 { continue }
            unique.append(frame)
        }
        return Pose3DTrack(frames: BodyModelMaths.steadied(unique), model: Pose3DTrack.secondModel)
    }
}
