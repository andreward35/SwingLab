import Foundation
import SwiftData
import CoreGraphics

/// Measurements already read from a swing's saved form. Screens that list every swing (Trends,
/// the library) ask for them each time they draw; reading hundreds again on every tap would
/// make them drag. A swing that has been measured again has different saved data and is read afresh.
enum MetricsCache {
    private static let lock = NSLock()
    private static var kept: [UUID: (data: Data, metrics: SwingMetrics)] = [:]

    static func metrics(for id: UUID, data: Data) -> SwingMetrics? {
        lock.lock()
        defer { lock.unlock() }
        if let hit = kept[id], hit.data == data { return hit.metrics }
        guard let made = try? JSONDecoder().decode(SwingMetrics.self, from: data) else { return nil }
        kept[id] = (data: data, metrics: made)
        return made
    }
}

@Model
final class Swing {
    var id: UUID = UUID()
    var date: Date = Date()
    var club: String = "7 Iron"
    var notes: String = ""
    var videoFileName: String = ""
    var isLeftHanded: Bool = false
    var cameraAngle: String = "dtl"         // "dtl" (down the line) or "faceOn"
    @Attribute(.externalStorage) var poseData: Data?
    @Attribute(.externalStorage) var clubData: Data?
    @Attribute(.externalStorage) var ballData: Data?
    @Attribute(.externalStorage) var pose3DData: Data?
    var metricsData: Data?
    var drawingsData: Data?
    /// What the camera was when range mode filmed the swing (`BallCamera`): the ball's
    /// numbers need the lens's angle and the phone's lean. Nil for an imported clip.
    var cameraData: Data?

    init(club: String, videoFileName: String, isLeftHanded: Bool, cameraAngle: String = "dtl") {
        self.cameraAngle = cameraAngle
        self.id = UUID()
        self.date = Date()
        self.club = club
        self.videoFileName = videoFileName
        self.isLeftHanded = isLeftHanded
    }

    /// False once the video has been removed to save space ("Keep swing videos" in Settings).
    /// Everything measured from it is kept.
    var hasVideo: Bool { !videoFileName.isEmpty }
    /// A swing whose video was removed points at a file that isn't there, never at the folder.
    var videoURL: URL { VideoStore.url(for: hasVideo ? videoFileName : "removed.mov") }
    var isFaceOn: Bool { cameraAngle == "faceOn" }

    func decodeClubTrack() -> ClubTrack? {
        guard let clubData else { return nil }
        return try? JSONDecoder().decode(ClubTrack.self, from: clubData)
    }

    func decodeBallTrack() -> BallTrack? {
        guard let ballData else { return nil }
        return try? JSONDecoder().decode(BallTrack.self, from: ballData)
    }

    /// The ball's launch, when it was measured.
    func decodeBallLaunch() -> BallLaunch? {
        guard let ballData else { return nil }
        return (try? JSONDecoder().decode(BallMeasured.self, from: ballData))?.launch
    }

    /// The camera as range mode recorded it, or a typical phone's when it did not.
    var ballCamera: BallCamera {
        guard let cameraData, let camera = try? JSONDecoder().decode(BallCamera.self, from: cameraData) else { return .assumed }
        return camera
    }

    var metrics: SwingMetrics? {
        guard let metricsData else { return nil }
        return MetricsCache.metrics(for: id, data: metricsData)
    }

    var drawings: [Drawing] {
        guard let drawingsData else { return [] }
        return (try? JSONDecoder().decode([Drawing].self, from: drawingsData)) ?? []
    }

    func decodePoseTrack() -> PoseTrack? {
        guard let poseData else { return nil }
        return try? JSONDecoder().decode(PoseTrack.self, from: poseData)
    }

    /// Re-runs the measurements on the stored body tracking (e.g. after changing handedness).
    func reanalyze() {
        guard let track = decodePoseTrack() else { return }
        let plane = drawings.first { $0.kind == .plane }?.points
        let previous = metrics
        var m = SwingAnalyzer(track: track, leftHanded: isLeftHanded, planeLine: plane,
                              faceOn: isFaceOn, club: decodeClubTrack(),
                              impactSoundTime: previous?.impactSoundTime).analyze()
        m.ballStruck = previous?.ballStruck
        metricsData = try? JSONEncoder().encode(m)
    }

    var label: String {
        "\(club) · \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    static let clubs = Clubs.all
}

enum VideoStore {
    static var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Videos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            // Encrypted with the phone's passcode (unreadable while the phone is locked) and
            // left out of iCloud and computer backups.
            PrivateStorage.prepare(dir)
        }
        return dir
    }

    static func url(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    /// Copies a temporary video into the app's storage and returns its file name.
    static func adopt(_ temp: URL) throws -> String {
        let ext = temp.pathExtension.isEmpty ? "mov" : temp.pathExtension
        let name = UUID().uuidString + "." + ext
        try FileManager.default.copyItem(at: temp, to: url(for: name))
        try? FileManager.default.removeItem(at: temp)
        protect(name)
        return name
    }

    static func protect(_ fileName: String) {
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url(for: fileName).path)
    }

    /// Removes every stored video. Returns how many files were removed.
    @discardableResult
    static func deleteAll() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files { try? FileManager.default.removeItem(at: file) }
        return files.count
    }

    static func delete(_ fileName: String) {
        // An empty name would be the folder itself, with every swing's video in it.
        guard !fileName.isEmpty else { return }
        try? FileManager.default.removeItem(at: url(for: fileName))
    }

    /// How much room the saved videos take, in bytes.
    static func bytesUsed() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(Int64(0)) { total, file in
            total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Room left on the phone for new swings, in gigabytes. Nil when the phone doesn't say.
    static func freeGB() -> Double? {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let bytes = values?.volumeAvailableCapacityForImportantUsage else { return nil }
        return Double(bytes) / 1_000_000_000
    }

    /// Removes the video of old swings when the golfer has chosen not to keep them for ever
    /// (`VideoKeeping`). The swing, its measurements and its body tracking stay. Returns how
    /// many videos were removed.
    @discardableResult
    static func removeOld(from swings: [Swing], keepDays: Int, now: Date = Date()) -> Int {
        var removed = 0
        for swing in due(swings, keepDays: keepDays, now: now) {
            delete(swing.videoFileName)
            swing.videoFileName = ""
            removed += 1
        }
        return removed
    }

    /// The swings whose video would be removed. A clip no swing was found in counts as not
    /// measured: its video is all there is of it.
    static func due(_ swings: [Swing], keepDays: Int, now: Date = Date()) -> [Swing] {
        guard keepDays > 0 else { return [] }
        return swings.filter { swing in
            VideoKeeping.isDue(recorded: swing.date, now: now, keepDays: keepDays,
                               hasVideo: swing.hasVideo,
                               measured: swing.metrics?.impactTime != nil,
                               hasNotes: !swing.notes.isEmpty,
                               hasDrawings: !swing.drawings.isEmpty)
        }
    }

    /// Empties the app's temporary folder: copies made to share (a clip with body lines, a
    /// voice-over), a video on its way in from Photos, range-mode footage not yet saved. These
    /// don't have the protection saved clips have, so none should outlive its use. Called when
    /// the app opens, before any of them can be in use, and by "Delete everything".
    @discardableResult
    static func clearTemporaryFiles() -> Int {
        let folder = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
        var removed = 0
        for file in files where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            if (try? FileManager.default.removeItem(at: file)) != nil { removed += 1 }
        }
        return removed
    }
}
