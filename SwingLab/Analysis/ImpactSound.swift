import Foundation
#if canImport(AVFoundation)
import AVFoundation       // not on the Linux machines that run the checks; only reading a file needs it
#endif

/// Finds the click of club on ball in a clip's soundtrack.
///
/// Sound pins impact down to about a thousandth of a second, far finer than video frames,
/// and its absence tells a practice swing from a real shot. Several range apps use the
/// microphone as their main impact trigger for the same reason.
enum ImpactSound {

    struct Hit {
        var time: Double        // seconds in the clip's timeline
        var strength: Double    // decibels above the background level
    }

    enum Outcome {
        case hit(Hit)
        case noStrike           // there is sound, but no sharp click near impact
        case noAudio            // the clip has no soundtrack
    }

    /// The microphone sits a few metres from the ball, so the click arrives late.
    /// 3 m at 343 m/s is about 9 ms.
    static let soundTravelDelay = 0.009

    /// Pure maths, tested on its own: the sharpest loud onset in a stretch of mono audio.
    static func find(in samples: [Float], sampleRate: Double, startTime: Double,
                     minimumStrength: Double = 15) -> Hit? {
        let hop = max(1, Int(sampleRate / 1000))            // 1 ms slices
        let count = samples.count / hop
        guard count >= 40 else { return nil }
        var energy = [Double](repeating: 0, count: count)
        samples.withUnsafeBufferPointer { buffer in
            for k in 0..<count {
                var sum = 0.0
                for i in (k * hop)..<((k + 1) * hop) {
                    let v = Double(buffer[i])
                    sum += v * v
                }
                energy[k] = sum / Double(hop)
            }
        }
        let background = max(energy.sorted()[count / 2], 1e-10)
        guard let peak = energy.indices.max(by: { energy[$0] < energy[$1] }) else { return nil }
        let strength = 10 * log10(energy[peak] / background)
        guard strength >= minimumStrength else { return nil }
        // Walk back to where the click began.
        var onset = peak
        var steps = 0
        while onset > 0, steps < 10, energy[onset - 1] > 0.1 * energy[peak] {
            onset -= 1
            steps += 1
        }
        let time = startTime + Double(onset * hop) / sampleRate - soundTravelDelay
        return Hit(time: time, strength: strength)
    }

    #if canImport(AVFoundation)
    /// Reads the soundtrack around `time` and looks for the strike.
    static func find(url: URL, near time: Double, window: Double = 0.2) async -> Outcome {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let duration = try? await asset.load(.duration).seconds,
              let reader = try? AVAssetReader(asset: asset) else { return .noAudio }
        let start = max(0, time - window)
        let end = min(duration, time + window)
        guard end > start else { return .noAudio }
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 48000),
                                       end: CMTime(seconds: end, preferredTimescale: 48000))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        guard reader.canAdd(output) else { return .noAudio }
        reader.add(output)
        guard reader.startReading() else { return .noAudio }

        var samples: [Float] = []
        var sampleRate = 44100.0
        var firstTime: Double?
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer),
                  let format = CMSampleBufferGetFormatDescription(buffer),
                  let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee else { continue }
            if firstTime == nil { firstTime = CMSampleBufferGetPresentationTimeStamp(buffer).seconds }
            sampleRate = description.mSampleRate
            let channels = max(1, Int(description.mChannelsPerFrame))
            let length = CMBlockBufferGetDataLength(block)
            var raw = [Int16](repeating: 0, count: length / 2)
            let status = raw.withUnsafeMutableBytes { pointer -> OSStatus in
                guard let base = pointer.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: (length / 2) * 2, destination: base)
            }
            guard status == kCMBlockBufferNoErr else { continue }
            var i = 0
            while i + channels <= raw.count {
                var sum: Float = 0
                for c in 0..<channels { sum += Float(raw[i + c]) }
                samples.append(sum / Float(channels) / 32768)
                i += channels
            }
        }
        // A read cut short is "couldn't listen", not "no strike": range mode throws away clips
        // with no strike when asked to keep real shots only.
        if reader.status == .failed { return .noAudio }
        guard samples.count > Int(sampleRate * 0.05), let firstTime else { return .noAudio }
        if let hit = find(in: samples, sampleRate: sampleRate, startTime: firstTime) {
            return .hit(hit)
        }
        return .noStrike
    }
    #endif
}
