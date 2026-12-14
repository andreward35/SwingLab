import Foundation
import CoreGraphics

// Plain value types for measurements and drawings. Kept free of SwiftData so the
// swing maths can be compiled and tested on its own (see Tools/swifttest).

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
    static let currentVersion = 7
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
    var hipLiftPct: Double?             // positive = hips higher at impact than address

    /// Which way the golfer faces, worked out from the backswing direction.
    var detectedLeftHanded: Bool?

    // Extra checkpoints from the eight-position swing sequence used in research (GolfDB).
    /// When the strike was heard in the clip's sound, if it was. Impact time then comes from this.
    var impactSoundTime: Double?
    /// true = a strike was heard, false = the clip has sound but no strike (a practice swing), nil = no sound.
    var ballStruck: Bool?

    var midBackswingTime: Double?       // lead arm level with the ground, going back
    var midDownswingTime: Double?       // lead arm level with the ground, coming down
    var finishTime: Double?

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

// MARK: - Tempo the way Tour Tempo and TPI describe it

extension SwingMetrics {
    /// Baked-in slow motion stretches the clock, so real-time comparisons don't apply.
    /// Face-on clips are the only ones with these two readings.
    var filmedFaceOn: Bool { swayPct != nil || hipShiftImpactPct != nil }

    var looksSlowMotion: Bool {
        guard let b = backswingDuration, let d = downswingDuration else { return false }
        return b + d > 2.0
    }

    /// Backswing/downswing counted in frames of 30 fps video (for example 24/8).
    var tempoFrames: (back: Int, down: Int)? {
        guard let b = backswingDuration, let d = downswingDuration, !looksSlowMotion else { return nil }
        return (Int((b * 30).rounded()), Int((d * 30).rounded()))
    }

    static let tourPatterns: [(back: Int, down: Int)] = [(18, 6), (21, 7), (24, 8), (27, 9), (30, 10)]

    var tempoDescription: String? {
        guard let b = backswingDuration, let d = downswingDuration else { return nil }
        if looksSlowMotion {
            return "This clip looks like slow motion, so its seconds aren't real time. The ratio still holds."
        }
        guard let frames = tempoFrames else { return nil }
        let total = frames.back + frames.down
        let nearest = Self.tourPatterns.min { abs($0.back + $0.down - total) < abs($1.back + $1.down - total) } ?? (24, 8)
        return String(format: "In 30 fps video frames that's %d/%d; the closest tour pattern in overall speed is %d/%d. Takeaway to impact took %.2f s (tour players: mostly %.1f–%.1f s, with downswings around %.1f–%.1f s).",
                      frames.back, frames.down, nearest.back, nearest.down, b + d,
                      Reference.swingSeconds.lowerBound, Reference.swingSeconds.upperBound,
                      Reference.downswingSeconds.lowerBound, Reference.downswingSeconds.upperBound)
    }
}
