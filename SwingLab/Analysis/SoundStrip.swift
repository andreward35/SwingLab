import Foundation
import AVFoundation

/// Makes a copy of a clip with the sound left out. The picture is copied as it is, not made
/// again, so it is quick and loses nothing. Kept apart from the app's own files and settings so
/// the cloud's dress rehearsal can run exactly this on a Mac (`Tools/analyze/main.swift`).
enum SoundStrip {
    enum Outcome {
        /// The clip has no sound: nothing to do.
        case alreadySilent
        /// A silent copy in the temporary folder, and when its first picture is shown.
        case made(URL, startsAt: Double)
        case failed(String)
    }

    static func silentCopy(of source: URL) async -> Outcome {
        let asset = AVURLAsset(url: source)
        guard let audio = try? await asset.loadTracks(withMediaType: .audio) else { return .failed("the clip could not be read") }
        if audio.isEmpty { return .alreadySilent }
        guard let video = try? await asset.loadTracks(withMediaType: .video).first,
              let range = try? await video.load(.timeRange),
              let transform = try? await video.load(.preferredTransform) else { return .failed("the clip has no picture") }

        let composition = AVMutableComposition()
        // Kept at the time it had in the original, so the moments already measured (address,
        // top, impact, every body position) still point at the same pictures.
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              (try? track.insertTimeRange(range, of: video, at: range.start)) != nil else { return .failed("the picture could not be copied") }
        track.preferredTransform = transform

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            return .failed("no copy could be started")
        }
        // Keep the container the clip already uses, so the file name still matches its contents.
        let ext = source.pathExtension.lowercased()
        let type: AVFileType = ext == "mp4" ? .mp4 : (ext == "m4v" ? .m4v : .mov)
        guard export.supportedFileTypes.contains(type) else { return .failed("that kind of file cannot be written") }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("silent-\(UUID().uuidString).\(ext.isEmpty ? "mov" : ext)")
        export.outputURL = temp
        export.outputFileType = type
        await export.export()
        guard export.status == .completed,
              let size = try? FileManager.default.attributesOfItem(atPath: temp.path)[.size] as? Int, size > 0 else {
            try? FileManager.default.removeItem(at: temp)
            return .failed("the copy was not finished (\(export.error?.localizedDescription ?? "no reason given"))")
        }
        return .made(temp, startsAt: range.start.seconds)
    }
}
