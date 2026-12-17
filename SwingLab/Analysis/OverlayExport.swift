import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo

enum OverlayExportError: LocalizedError {
    case noVideo
    case cannotRead(String)
    case cannotWrite(String)

    var errorDescription: String? {
        switch self {
        case .noVideo: return "That clip has no picture."
        case .cannotRead(let why): return "Couldn't read the clip: \(why)"
        case .cannotWrite(let why): return "Couldn't write the new clip: \(why)"
        }
    }
}

/// Makes a copy of a clip with the body lines drawn into the picture, for sending to a coach or
/// keeping. Everything happens on the phone. No sound is copied, and the original is untouched.
enum OverlayExport {

    /// The new clip and what went into it.
    struct Made: Sendable {
        let url: URL
        let frames: Int
        let width: Int
        let height: Int
    }

    /// Ordinary video colour (what every phone, computer and messaging app shows correctly).
    /// An iPhone camera clip is HDR by default; copied as it is into an ordinary file its
    /// colours come out flat, so the pictures are asked for, and written, in these.
    private static let ordinaryColour: [String: Any] = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
    ]

    static func make(url: URL, track: PoseTrack,
                     progress: @escaping @Sendable (Double) -> Void) async throws -> Made {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else {
            throw OverlayExportError.noVideo
        }
        let (size, transform) = try await video.load(.naturalSize, .preferredTransform)
        let duration = try await asset.load(.duration).seconds
        let width = Int(abs(size.width).rounded()), height = Int(abs(size.height).rounded())
        guard width > 0, height > 0 else { throw OverlayExportError.noVideo }

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            AVVideoColorPropertiesKey: ordinaryColour
        ])
        output.alwaysCopiesSampleData = true        // the frames are drawn on
        guard reader.canAdd(output) else { throw OverlayExportError.cannotRead("unsupported picture format") }
        reader.add(output)

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwingLab-lines-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: ordinaryColour,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(4_000_000, width * height * 6)]
        ])
        input.transform = transform                 // keep it upright the same way the original is
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(input) else { throw OverlayExportError.cannotWrite("unsupported picture size") }
        writer.add(input)

        guard reader.startReading() else {
            throw OverlayExportError.cannotRead(reader.error?.localizedDescription ?? "unknown error")
        }
        guard writer.startWriting() else {
            throw OverlayExportError.cannotWrite(writer.error?.localizedDescription ?? "unknown error")
        }

        let geometry = OverlayGeometry(width: Double(width), height: Double(height),
                                       a: Double(transform.a), b: Double(transform.b), c: Double(transform.c),
                                       d: Double(transform.d), tx: Double(transform.tx), ty: Double(transform.ty))
        var started = false
        var frames = 0
        var lastReported = 0.0
        do {
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                let time = CMSampleBufferGetPresentationTimeStamp(sample)
                guard time.seconds.isFinite, let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                if !started {
                    writer.startSession(atSourceTime: time)
                    started = true
                }
                if let pose = track.frame(nearest: time.seconds), abs(pose.t - time.seconds) < 0.05 {
                    draw(pose, into: buffer, geometry: geometry)
                }
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else {
                        throw OverlayExportError.cannotWrite(writer.error?.localizedDescription ?? "the writer stopped")
                    }
                    try await Task.sleep(for: .milliseconds(5))
                }
                guard adaptor.append(buffer, withPresentationTime: time) else {
                    throw OverlayExportError.cannotWrite(writer.error?.localizedDescription ?? "a frame was refused")
                }
                frames += 1
                if duration > 0 {
                    let p = min(1, time.seconds / duration)
                    if p - lastReported >= 0.02 {
                        lastReported = p
                        progress(p)
                    }
                }
            }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        if reader.status == .failed {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw OverlayExportError.cannotRead(reader.error?.localizedDescription ?? "unknown error")
        }
        guard started else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw OverlayExportError.noVideo
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: destination)
            throw OverlayExportError.cannotWrite(writer.error?.localizedDescription ?? "unknown error")
        }
        progress(1)
        return Made(url: destination, frames: frames, width: width, height: height)
    }

    private static let bones: [(Joint, Joint)] = [
        (.neck, .leftShoulder), (.neck, .rightShoulder),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.nose, .neck)
    ]

    /// Draws the same lines the app shows over the video: green limbs, white joints, a cyan spine.
    private static func draw(_ pose: PoseFrame, into buffer: CVPixelBuffer, geometry: OverlayGeometry) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let context = CGContext(data: base, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        let sx = Double(w) / geometry.width, sy = Double(h) / geometry.height

        /// A joint's place in this frame's pixels (the drawing surface counts up from the bottom).
        func place(_ joint: Joint) -> CGPoint? {
            guard let p = pose.point(joint), let q = geometry.stored(x: Double(p.x), y: Double(p.y)) else { return nil }
            return CGPoint(x: q.x * sx, y: Double(h) - q.y * sy)
        }
        func middle(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
            if let a, let b { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            return a ?? b
        }
        let line = max(2, CGFloat(geometry.uprightSize.height) / 350)
        context.setLineCap(.round)

        context.setStrokeColor(red: 0.2, green: 0.85, blue: 0.3, alpha: 0.9)
        context.setLineWidth(line)
        for (a, b) in bones {
            guard let pa = place(a), let pb = place(b) else { continue }
            context.move(to: pa)
            context.addLine(to: pb)
            context.strokePath()
        }
        if let s = middle(place(.leftShoulder), place(.rightShoulder)) ?? place(.neck),
           let hips = middle(place(.leftHip), place(.rightHip)) ?? place(.root) {
            context.setStrokeColor(red: 0.2, green: 0.85, blue: 1, alpha: 1)
            context.setLineWidth(line * 1.5)
            context.move(to: hips)
            context.addLine(to: s)
            context.strokePath()
        }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        for joint in Joint.allCases {
            guard let p = place(joint) else { continue }
            context.fillEllipse(in: CGRect(x: p.x - line * 1.5, y: p.y - line * 1.5, width: line * 3, height: line * 3))
        }
    }
}
