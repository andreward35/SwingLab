import Foundation
import SwiftData

/// Simulated swings for the automated screenshot run (launch with `-demoSwings YES`).
/// They have body tracking, measurements and a made-up 3D figure but no video, so the player
/// stays black.
enum DemoData {
    static func seedIfEmpty(_ context: ModelContext) {
        let existing = (try? context.fetchCount(FetchDescriptor<Swing>())) ?? 0
        guard existing == 0 else { return }

        let setups: [(club: String, back: Double, down: Double, early: Double, standUp: Double, hoursAgo: Double)] = [
            ("7 Iron", 0.80, 0.30, 0.22, 0.30, 50),
            ("7 Iron", 0.84, 0.29, 0.18, 0.25, 49.9),
            ("7 Iron", 0.88, 0.30, 0.14, 0.18, 49.8),
            ("Driver", 0.95, 0.31, 0.10, 0.12, 2.2),
            ("7 Iron", 0.90, 0.30, 0.06, 0.08, 2.1),
            ("7 Iron", 0.91, 0.30, 0.03, 0.04, 2.0)
        ]
        for (index, s) in setups.enumerated() {
            var generator = SyntheticSwing()
            generator.back = s.back
            generator.down = s.down
            generator.earlyExtension = s.early
            generator.standUp = s.standUp
            generator.seed = UInt64(index + 1)
            let track = generator.make().track
            let metrics = SwingAnalyzer(track: track, leftHanded: false).analyze()

            let swing = Swing(club: s.club, videoFileName: "demo-\(index).mov", isLeftHanded: false)
            swing.date = Date().addingTimeInterval(-s.hoursAgo * 3600)
            swing.notes = "Simulated swing (demo data)"
            swing.poseData = try? JSONEncoder().encode(track)
            swing.metricsData = try? JSONEncoder().encode(metrics)
            // A made-up 3D swing too, so the 3D body view has something to show.
            if let address = metrics.addressTime, let top = metrics.topTime, let impact = metrics.impactTime {
                // Marked as the second body model's, so the demo shows the screen a real swing gets.
                var figure = Synthetic3D.track(address: address, top: top, impact: impact)
                figure.model = Pose3DTrack.secondModel
                swing.pose3DData = try? JSONEncoder().encode(figure)
            }
            // And a made-up ball launch, so the ball's card has something to show.
            var launch = BallLaunch()
            launch.speed = s.club == "Driver" ? 64.8 : 52.3
            launch.launchAngle = s.club == "Driver" ? 12.4 : 17.2
            launch.startDirection = [-2.1, 0.4, 1.6, -0.9, 2.8, -1.2][index % 6]
            launch.curve = 0.9
            launch.followedFor = 0.5
            launch.sightings = 24
            launch.cameraMeasured = true
            swing.ballData = try? JSONEncoder().encode(BallMeasured(points: [], launch: launch))
            context.insert(swing)
        }
        try? context.save()
    }
}
