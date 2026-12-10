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
