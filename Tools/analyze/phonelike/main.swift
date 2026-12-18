import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo
import VideoToolbox

// Rehearsal only: turns a small reference clip into a file shaped like an iPhone recording, so
// the analysis can be tried on that shape before the owner's own videos arrive. Same pictures
// and timing, in a 1080 x 1920 portrait frame, HEVC in a .mov.
// usage: phonelike <in.mp4> <out.mov> <upright | rotated | hdr | mirrored | sound | strike> [seconds]
//   upright: stored upright, as an editing app writes it
//   mirrored: upright, with the picture flipped side to side, which turns a right-handed
//            swing into a left-handed one (the nearest thing to a left-hander's phone video)
//   rotated: stored on its side with a "turn me" note, as the iPhone camera writes portrait video
//   hdr:     rotated, and marked as 10-bit HDR (HLG), the iPhone camera's default
//   sound:   rotated, with a sound track (a plain tone), as range mode records with the
//            microphone on: for rehearsing the removal of sound from a clip
//   strike:  rotated, with a quiet hiss and one sharp click at the time given in seconds: for
//            rehearsing how the app times impact from the sound of the strike
// Ends with a check that the new file, shown the right way up, matches the clip it came from.

let args = CommandLine.arguments
guard args.count >= 4, ["upright", "rotated", "hdr", "mirrored", "sound", "strike"].contains(args[3]),
      args[3] != "strike" || (args.count >= 5 && Double(args[4]) != nil) else {
    print("usage: phonelike <in.mp4> <out.mov> <upright | rotated | hdr | mirrored | sound | strike> [seconds]")
    exit(2)
}
let sourceURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])
let mode = args[3]
try? FileManager.default.removeItem(at: outURL)

let shown = CGSize(width: 1080, height: 1920)
let rotated = mode == "rotated" || mode == "hdr" || mode == "sound" || mode == "strike"
let mirrored = mode == "mirrored"
let stored = rotated ? CGSize(width: shown.height, height: shown.width) : shown

/// Where a picture of this size sits in the portrait frame: as large as fits, centred.
func fit(_ size: CGSize, in frame: CGSize) -> CGRect {
    let scale = min(frame.width / size.width, frame.height / size.height)
    let w = size.width * scale, h = size.height * scale
    return CGRect(x: (frame.width - w) / 2, y: (frame.height - h) / 2, width: w, height: h)
}

let source = AVURLAsset(url: sourceURL)
guard let track = try? await source.loadTracks(withMediaType: .video).first else {
    print("phonelike: could not open \(sourceURL.lastPathComponent) as a video")
    exit(1)
}
let reader = try AVAssetReader(asset: source)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(output)

var compression: [String: Any] = [AVVideoAverageBitRateKey: 12_000_000]
var settings: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.hevc,
                               AVVideoWidthKey: Int(stored.width), AVVideoHeightKey: Int(stored.height)]
if mode == "hdr" {
    compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
    settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                                           AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                                           AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
}
settings[AVVideoCompressionPropertiesKey] = compression

let writer = try AVAssetWriter(outputURL: outURL, fileType: .mov)
guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
    print("phonelike: this Mac can't write a \(mode) file")
    exit(3)
}
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
// The iPhone's own note for portrait video: a quarter turn clockwise, moved back into view.
if rotated { input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: stored.height, ty: 0) }
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: Int(stored.width), kCVPixelBufferHeightKey as String: Int(stored.height)
])
writer.add(input)
guard writer.startWriting() else {
    print("phonelike: could not start writing a \(mode) file: \(writer.error?.localizedDescription ?? "no reason given")")
    exit(3)
}
writer.startSession(atSourceTime: .zero)
reader.startReading()

var written = 0
var first: CMTime?
while let sample = output.copyNextSampleBuffer() {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    var picture: CGImage?
    VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &picture)
    guard let picture, let pool = adaptor.pixelBufferPool else { continue }
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    guard let made else { continue }
    CVPixelBufferLockBaseAddress(made, [])
    if let context = CGContext(data: CVPixelBufferGetBaseAddress(made), width: Int(stored.width), height: Int(stored.height),
                               bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(made),
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
        context.setFillColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1)
        context.fill(CGRect(origin: .zero, size: stored))
        if rotated {
            // Lay the upright picture on its left side: its top goes to the stored frame's left
            // edge, which is where the iPhone's quarter turn clockwise brings it back from.
            context.translateBy(x: stored.width, y: 0)
            context.rotate(by: .pi / 2)
        }
        if mirrored {
            context.translateBy(x: shown.width, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        context.interpolationQuality = .high
        context.draw(picture, in: fit(CGSize(width: picture.width, height: picture.height), in: shown))
    }
    CVPixelBufferUnlockBaseAddress(made, [])
    let time = CMSampleBufferGetPresentationTimeStamp(sample)
    if first == nil { first = time }
    while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
    if !adaptor.append(made, withPresentationTime: CMTimeSubtract(time, first ?? .zero)) {
        print("phonelike: writing stopped after \(written) pictures: \(writer.error?.localizedDescription ?? "no reason given")")
        exit(3)
    }
    written += 1
}
input.markAsFinished()
await writer.finishWriting()
guard writer.status == .completed, written > 0 else {
    print("phonelike: the \(mode) file was not finished: \(writer.error?.localizedDescription ?? "no pictures read")")
    exit(3)
}

// A sound track beside the picture, as long as the clip, put in without touching the pictures:
// a quiet tone, or a hiss with one click in it.
var soundTracks = 0
if mode == "sound" || mode == "strike" {
    let folder = FileManager.default.temporaryDirectory
    let toneURL = folder.appendingPathComponent("phonelike-tone-\(UUID().uuidString).m4a")
    let joinedURL = folder.appendingPathComponent("phonelike-joined-\(UUID().uuidString).mov")
    let silent = AVURLAsset(url: outURL)
    let seconds = (try? await silent.load(.duration).seconds) ?? 0
    do {
        guard seconds > 0, let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(44_100 * seconds)),
              let samples = buffer.floatChannelData?[0] else {
            print("phonelike: no tone could be made")
            exit(3)
        }
        buffer.frameLength = buffer.frameCapacity
        if mode == "strike", let clickAt = Double(args[4]) {
            // A faint hiss, as a quiet range would be, and a click of a few thousandths of a
            // second that starts sharply and dies away, as club on ball does.
            var seed: UInt64 = 0x2545F4914F6CDD1D
            let begins = Int(clickAt * 44_100)
            for i in 0..<Int(buffer.frameLength) {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let hiss = (Double(seed >> 40) / Double(1 << 24) - 0.5) * 0.004
                var click = 0.0
                if i >= begins, i < begins + 441 {
                    let since = Double(i - begins) / 44_100
                    click = sin(2 * Double.pi * 3_000 * since) * exp(-since * 600) * 0.8
                }
                samples[i] = Float(hiss + click)
            }
        } else {
            for i in 0..<Int(buffer.frameLength) {
                samples[i] = Float(sin(2 * Double.pi * 440 * Double(i) / 44_100) * 0.2)
            }
        }
        // The file is finished when this goes out of use at the end of the block.
        let file = try AVAudioFile(forWriting: toneURL, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
                                                                  AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        try file.write(from: buffer)
    } catch {
        print("phonelike: the tone could not be written: \(error.localizedDescription)")
        exit(3)
    }
    let tone = AVURLAsset(url: toneURL)
    let joined = AVMutableComposition()
    guard let picture = try? await silent.loadTracks(withMediaType: .video).first,
          let sound = try? await tone.loadTracks(withMediaType: .audio).first,
          let pictureRange = try? await picture.load(.timeRange),
          let soundRange = try? await sound.load(.timeRange),
          let turnNote = try? await picture.load(.preferredTransform),
          let pictureTrack = joined.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
          let soundTrack = joined.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
          (try? pictureTrack.insertTimeRange(pictureRange, of: picture, at: .zero)) != nil,
          (try? soundTrack.insertTimeRange(CMTimeRange(start: soundRange.start, duration: CMTimeMinimum(soundRange.duration, pictureRange.duration)),
                                           of: sound, at: .zero)) != nil,
          let export = AVAssetExportSession(asset: joined, presetName: AVAssetExportPresetPassthrough) else {
        print("phonelike: the tone could not be put beside the picture")
        exit(3)
    }
    pictureTrack.preferredTransform = turnNote
    export.outputURL = joinedURL
    export.outputFileType = .mov
    await export.export()
    guard export.status == .completed else {
        print("phonelike: the file with sound was not finished: \(export.error?.localizedDescription ?? "no reason given")")
        exit(3)
    }
    try? FileManager.default.removeItem(at: outURL)
    try FileManager.default.moveItem(at: joinedURL, to: outURL)
    try? FileManager.default.removeItem(at: toneURL)
    soundTracks = ((try? await AVURLAsset(url: outURL).loadTracks(withMediaType: .audio)) ?? []).count
    guard soundTracks > 0 else {
        print("phonelike: the new file has no sound track")
        exit(3)
    }
}

// What was made, and whether it shows the same thing as the clip it came from.
let result = AVURLAsset(url: outURL)
guard let newTrack = try? await result.loadTracks(withMediaType: .video).first else {
    print("phonelike: the new file can't be opened")
    exit(1)
}
let size = (try? await newTrack.load(.naturalSize)) ?? .zero
let turn = (try? await newTrack.load(.preferredTransform)) ?? .identity
let rate = (try? await newTrack.load(.nominalFrameRate)) ?? 0
let length = (try? await result.load(.duration).seconds) ?? 0
var codec = "?", colour = "?", depth = "?"
if let format = (try? await newTrack.load(.formatDescriptions))?.first {
    let code = CMFormatDescriptionGetMediaSubType(format)
    codec = String(bytes: [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }, encoding: .ascii) ?? "?"
    // Whether the HDR-style file really is one: its colour curve and how many bits each colour gets.
    let extras = (CMFormatDescriptionGetExtensions(format) as? [String: Any]) ?? [:]
    colour = (extras[kCMFormatDescriptionExtension_TransferFunction as String] as? String) ?? "not said"
    depth = (extras["BitsPerComponent"] as? Int).map { String($0) } ?? "not said"
}
let bytes = ((try? FileManager.default.attributesOfItem(atPath: outURL.path))?[.size] as? Int) ?? 0

/// The middle picture as a player would show it, shrunk to 27 x 48 greys.
func greys(_ asset: AVURLAsset, at seconds: Double, padded: Bool) async -> [Double]? {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    guard let image = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image else { return nil }
    let w = 27, h = 48
    var pixels = [UInt8](repeating: 0, count: w * h)
    let drawn: Bool = pixels.withUnsafeMutableBytes { raw in
        guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        context.setFillColor(gray: 0.05, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let whole = CGSize(width: w, height: h)
        context.draw(image, in: padded ? fit(CGSize(width: image.width, height: image.height), in: whole) : CGRect(origin: .zero, size: whole))
        return true
    }
    return drawn ? pixels.map(Double.init) : nil
}
func alike(_ a: [Double], _ b: [Double]) -> Double {
    let ma = a.reduce(0, +) / Double(a.count), mb = b.reduce(0, +) / Double(b.count)
    var top = 0.0, da = 0.0, db = 0.0
    for i in 0..<min(a.count, b.count) {
        top += (a[i] - ma) * (b[i] - mb)
        da += (a[i] - ma) * (a[i] - ma)
        db += (b[i] - mb) * (b[i] - mb)
    }
    return da > 0 && db > 0 ? top / (da * db).squareRoot() : 0
}
var match = 0.0
if let before = await greys(source, at: length / 2 + (first?.seconds ?? 0), padded: true),
   var after = await greys(result, at: length / 2, padded: false) {
    if mirrored {
        // Flipped back, row by row, it should be the picture it was made from.
        let w = 27
        after = stride(from: 0, to: after.count, by: w).flatMap { Array(after[$0..<min($0 + w, after.count)].reversed()) }
    }
    match = alike(before, after)
}
print(String(format: "phonelike %@: %d pictures, %.2f s, %.0f fps, stored %.0f x %.0f, codec %@, turn note (%.0f %.0f %.0f %.0f), colour curve %@, bits %@, %.1f MB, sound tracks %d, looks like the original %.2f",
             mode, written, length, Double(rate), size.width, size.height, codec, turn.a, turn.b, turn.c, turn.d, colour, depth, Double(bytes) / 1_048_576, soundTracks, match))
if match < 0.8 {
    print("phonelike: the new file does not show the same picture as the clip it came from")
    exit(1)
}
