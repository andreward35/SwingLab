import Foundation
import SwiftData
import CoreGraphics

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

    init(club: String, videoFileName: String, isLeftHanded: Bool, cameraAngle: String = "dtl") {
        self.cameraAngle = cameraAngle
        self.id = UUID()
        self.date = Date()
        self.club = club
        self.videoFileName = videoFileName
        self.isLeftHanded = isLeftHanded
    }

    var videoURL: URL { VideoStore.url(for: videoFileName) }
    var isFaceOn: Bool { cameraAngle == "faceOn" }

    func decodeClubTrack() -> ClubTrack? {
        guard let clubData else { return nil }
        return try? JSONDecoder().decode(ClubTrack.self, from: clubData)
    }

    func decodeBallTrack() -> BallTrack? {
        guard let ballData else { return nil }
        return try? JSONDecoder().decode(BallTrack.self, from: ballData)
    }

    var metrics: SwingMetrics? {
        guard let metricsData else { return nil }
        return try? JSONDecoder().decode(SwingMetrics.self, from: metricsData)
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

    static let clubs = ["Driver", "3 Wood", "5 Wood", "Hybrid", "4 Iron", "5 Iron", "6 Iron",
                        "7 Iron", "8 Iron", "9 Iron", "PW", "GW", "SW", "LW"]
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
        try? FileManager.default.removeItem(at: url(for: fileName))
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
