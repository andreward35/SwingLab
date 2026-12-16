import Foundation
#if canImport(CoreGraphics)
import CoreGraphics      // not on the Linux machines that run the checks; Foundation has the same types there
#endif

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
    static let currentVersion = 11
    var version: Int?

    var addressTime: Double?
    var topTime: Double?
    var impactTime: Double?

    var backswingDuration: Double?
    var downswingDuration: Double?
    var tempoRatio: Double?
    /// How long the hands stay within a tenth of a torso length of their highest point.
    var topPauseDuration: Double?

    var spineAngleAddress: Double?
    var spineAngleTop: Double?
    var spineAngleImpact: Double?
    var postureChange: Double?          // impact minus address; negative = standing up

    var feetMovePct: Double?            // how far the feet seem to move, address to impact: the picture moving
    var sizeChangePct: Double?          // how much every part of the body grows or shrinks together: the picture zooming
    var hipDriftPct: Double?            // positive = hips moved toward the ball by impact
    var headMoveTopPct: Double?         // head travel, address -> top
    var headMoveImpactPct: Double?      // head travel, address -> impact
    var headRisePct: Double?            // positive = head higher at impact than address
    var trailKneeFlexAddress: Double?
    var hipLiftPct: Double?             // positive = hips higher at impact than address

    /// Which way the golfer faces, worked out from the lean at address or the backswing direction.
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
    var filmedFaceOn: Bool { swayPct != nil || hipShiftImpactPct != nil || sideTiltImpact != nil }

    /// The picture itself moved during the swing (see `Reference.pictureMoved`), so nothing was
    /// measured from where the head, hips and hands are.
    var pictureMoved: Bool {
        (feetMovePct ?? 0) > Reference.pictureMoved * 100 || (sizeChangePct ?? 0) > Reference.pictureResized * 100
    }

    /// What the scorecard says about a picture that moved.
    var pictureMovedNote: String? {
        pictureMoved ? "The picture moved during this swing, so head, hip and hand positions are not shown. Tempo and the angles are still measured." : nil
    }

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

    // MARK: Tempo in four parts: the ratio, the backswing, the pause at the top, the downswing

    /// The pause at the top as a share of the whole swing (takeaway to impact), in %.
    /// A share holds for slow-motion clips too, where seconds do not.
    var topPauseShare: Double? {
        guard let p = topPauseDuration, let b = backswingDuration, let d = downswingDuration, b + d > 0 else { return nil }
        return p / (b + d) * 100
    }

    /// The four tempo numbers as short labels and values, for the numbers grid and the voice.
    var tempoParts: [(name: String, value: String)] {
        guard let ratio = tempoRatio, let b = backswingDuration, let d = downswingDuration else { return [] }
        var out = [(name: "Tempo", value: String(format: "%.1f : 1", ratio)),
                   (name: "Backswing", value: String(format: "%.2f s", b))]
        if let p = topPauseDuration {
            out.append((name: "Pause at the top", value: looksSlowMotion
                        ? String(format: "%.0f%% of the swing", topPauseShare ?? 0) : String(format: "%.2f s", p)))
        }
        out.append((name: "Downswing", value: String(format: "%.2f s", d)))
        return out
    }

    /// One sentence on the pause at the top against the professionals. Shown, never graded.
    var topPauseDescription: String? {
        guard let p = topPauseDuration, let share = topPauseShare else { return nil }
        let band = Reference.topPauseShare
        let lead = looksSlowMotion
            ? String(format: "Your hands stayed at the top for about %.0f%% of the swing", share)
            : String(format: "Your hands stayed at the top for %.2f s, about %.0f%% of the swing", p, share)
        let tour = String(format: "tour players: about %.0f%%, nearly all between %.0f%% and %.0f%%",
                          band.typical, band.watchBelow ?? 0, band.watchAbove ?? 0)
        switch band.severity(share) {
        case .good: return "\(lead) (\(tour))."
        default:
            return share < band.typical
                ? "\(lead), a quicker change of direction than nearly all tour players (\(tour))."
                : "\(lead), a longer pause than nearly all tour players (\(tour))."
        }
    }
}
