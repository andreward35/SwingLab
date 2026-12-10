import Foundation
import SwiftData
import CoreGraphics

enum Severity: String, Codable, Sendable {
    case good, watch, fault
}

struct Finding: Codable, Identifiable, Sendable {
    var id = UUID()
    var title: String
    var detail: String
    var severity: Severity
    var drill: String? = nil        // one thing to try at the range
}

/// Everything measured from one swing. Angles are degrees; "pct" values are % of torso length.
struct SwingMetrics: Codable, Sendable {
    /// Bumped whenever the analysis changes, so older swings get re-measured when opened.
    static let currentVersion = 4
    var version: Int?

    var addressTime: Double?
    var topTime: Double?
    var impactTime: Double?

    var backswingDuration: Double?
    var downswingDuration: Double?
    var tempoRatio: Double?

    var spineAngleAddress: Double?
    var spineAngleTop: Double?
    var spineAngleImpact: Double?
    var postureChange: Double?          // impact minus address; negative = standing up

    var hipDriftPct: Double?            // positive = hips moved toward the ball by impact
    var headMoveTopPct: Double?         // head travel, address -> top
    var headMoveImpactPct: Double?      // head travel, address -> impact
    var headRisePct: Double?            // positive = head higher at impact than address
    var trailKneeFlexAddress: Double?

    // Face-on clips
    var swayPct: Double?                    // hips moving away from the target by the top
    var hipShiftImpactPct: Double?          // hips moving toward the target by impact
    var headSwayTopPct: Double?             // head moving away from the target by the top
    var headShiftImpactPct: Double?         // head moving toward the target by impact
    var sideTiltImpact: Double?             // upper body leaning away from the target at impact, degrees
    var leadArmAngleTop: Double?            // 180 = perfectly straight
    var stanceWidthRatio: Double?           // ankle width / shoulder width

    // Club tracking (experimental)
    var shaftSteepeningDeg: Double?         // shaft steeper (+) or shallower (-) coming down than going back
    var clubTrackQuality: Double?           // share of swing frames where the club was found

    var handPathShiftPct: Double?           // downswing hand path vs backswing; positive = farther from you
    var handsAbovePlaneImpactPct: Double?   // hands above your address shaft line at impact (needs a plane line)
    var handsVsShoulderPlaneTopPct: Double? // hands above the ball-to-shoulder line at the top (needs a plane line)

    var findings: [Finding] = []
}

struct Drawing: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case line, angle, plane, ball }
    var id = UUID()
    var kind: Kind
    var points: [CGPoint]       // normalised to the video frame, top-left origin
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
        let m = SwingAnalyzer(track: track, leftHanded: isLeftHanded, planeLine: plane,
                              faceOn: isFaceOn, club: decodeClubTrack()).analyze()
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
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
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
        return name
    }

    static func delete(_ fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }
}
