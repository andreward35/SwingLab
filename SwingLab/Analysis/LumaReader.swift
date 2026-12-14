import Foundation
import AVFoundation
import CoreGraphics

/// One video frame as plain brightness values, in the orientation the file stores it.
struct LumaFrame {
    let t: Double
    let width: Int
    let height: Int
    let pixels: [UInt8]

    /// Average brightness of the 3×3 block centred on (x, y).
    func mean3(_ x: Int, _ y: Int) -> Int {
        let cx = min(max(x, 1), width - 2)
        let cy = min(max(y, 1), height - 2)
        var sum = 0
        for dy in -1...1 {
            let row = (cy + dy) * width + cx
            sum += Int(pixels[row - 1]) + Int(pixels[row]) + Int(pixels[row + 1])
        }
        return sum / 9
    }
}

enum BufferOrientation {
    case up, right, left, down
}

/// Converts between "upright" video coordinates (what you see) and stored pixel coordinates.
struct FrameMapper {
    let orientation: BufferOrientation
    let width: Int
    let height: Int

    var uprightWidth: Double {
        (orientation == .right || orientation == .left) ? Double(height) : Double(width)
    }
    var uprightHeight: Double {
        (orientation == .right || orientation == .left) ? Double(width) : Double(height)
    }

    /// Upright normalised (u, v), top-left origin -> stored pixel.
    func pixel(u: Double, v: Double) -> (Int, Int) {
        let w = Double(width)
        let h = Double(height)
        switch orientation {
        case .up: return (Int(u * w), Int(v * h))
        case .right: return (Int(v * w), Int((1 - u) * h))
        case .left: return (Int((1 - v) * w), Int(u * h))
        case .down: return (Int((1 - u) * w), Int((1 - v) * h))
        }
    }

    func inside(u: Double, v: Double) -> Bool {
        u >= 0 && u < 1 && v >= 0 && v < 1
    }
}

/// The golfer's body as a set of fat line segments, so motion from the body can be ignored.
struct BodyMask {
    private var segments: [(CGPoint, CGPoint, Double)] = []

    /// Points are in aspect-true space: x multiplied by the aspect ratio, y as is.
    init(frame: PoseFrame, aspect: Double, torso L: Double) {
        func pt(_ j: Joint) -> CGPoint? {
            guard let q = frame.point(j) else { return nil }
            return CGPoint(x: q.x * aspect, y: q.y)
        }
        func add(_ a: Joint, _ b: Joint, _ radius: Double) {
            if let p = pt(a), let q = pt(b) { segments.append((p, q, radius * L)) }
        }
        add(.leftShoulder, .rightHip, 0.3)
        add(.rightShoulder, .leftHip, 0.3)
        add(.leftShoulder, .leftHip, 0.25)
        add(.rightShoulder, .rightHip, 0.25)
        add(.leftShoulder, .rightShoulder, 0.2)
        add(.nose, .neck, 0.3)
        add(.leftHip, .leftKnee, 0.18)
        add(.leftKnee, .leftAnkle, 0.15)
        add(.rightHip, .rightKnee, 0.18)
        add(.rightKnee, .rightAnkle, 0.15)
        add(.leftShoulder, .leftElbow, 0.14)
        add(.leftElbow, .leftWrist, 0.13)
        add(.rightShoulder, .rightElbow, 0.14)
        add(.rightElbow, .rightWrist, 0.13)
    }

    func contains(_ p: CGPoint) -> Bool {
        for (a, b, radius) in segments {
            let abx = Double(b.x - a.x), aby = Double(b.y - a.y)
            let apx = Double(p.x - a.x), apy = Double(p.y - a.y)
            let len2 = abx * abx + aby * aby
            let s = len2 > 0 ? max(0, min(1, (apx * abx + apy * aby) / len2)) : 0
            let dx = apx - s * abx, dy = apy - s * aby
            if dx * dx + dy * dy < radius * radius { return true }
        }
        return false
    }
}

enum LumaReader {

    /// Decodes the video between `start` and `end` and hands each sampled frame to `handle`.
    /// Return false from `handle` to stop early.
    static func read(url: URL, from start: Double? = nil, to end: Double? = nil, targetFPS: Double = 60,
                     progress: (@Sendable (Double) -> Void)? = nil,
                     handle: (LumaFrame, FrameMapper) -> Bool) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw PoseExtractorError.noVideoTrack
        }
        let duration = try await asset.load(.duration).seconds
        let t = try await track.load(.preferredTransform)

        var orientation = BufferOrientation.up
        switch PoseExtractor.quarterTurns(for: t) {
        case 1: orientation = .right
        case 3: orientation = .left
        case 2: orientation = .down
        default: break
        }

        let s = max(0, start ?? 0)
        let e = min(duration, end ?? duration)
        guard e > s else { return }

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: s, preferredTimescale: 600),
                                       end: CMTime(seconds: e, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw PoseExtractorError.readerFailed("this kind of video can't be decoded") }
        reader.add(output)
        guard reader.startReading() else {
            throw PoseExtractorError.readerFailed(reader.error?.localizedDescription ?? "unknown error")
        }

        let minInterval = (1.0 / targetFPS) * 0.9
        var lastTime = -Double.infinity

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard time.isFinite, time - lastTime >= minInterval,
                  let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            lastTime = time

            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            let w = CVPixelBufferGetWidthOfPlane(buffer, 0)
            let h = CVPixelBufferGetHeightOfPlane(buffer, 0)
            let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
            var pixels = [UInt8](repeating: 0, count: w * h)
            if let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) {
                pixels.withUnsafeMutableBytes { dst in
                    guard let d = dst.baseAddress else { return }
                    for row in 0..<h {
                        memcpy(d + row * w, base + row * bytesPerRow, w)
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)

            guard w > 4, h > 4 else { continue }
            let keepGoing = handle(LumaFrame(t: time, width: w, height: h, pixels: pixels),
                                   FrameMapper(orientation: orientation, width: w, height: h))
            progress?(min(1, (time - s) / (e - s)))
            if !keepGoing {
                reader.cancelReading()
                break
            }
        }
        // A read that stopped partway (the phone locked, say) must not pass as a whole clip.
        if reader.status == .failed {
            throw PoseExtractorError.readerFailed(reader.error?.localizedDescription ?? "reading stopped partway")
        }
    }
}
