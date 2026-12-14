import Foundation

/// Where good players sit on each measurement, and where a reading starts to count as off.
///
/// The numbers come from running this app's own body tracking over about a thousand swings by
/// tour professionals (the public GolfDB research set; see Docs/swing-knowledge.md). A reading is
/// "watch" once it is outside what roughly 19 in 20 of those professionals measured, and a
/// "fault" once it is beyond nearly all of them. Every screen and the voice read their limits
/// from here, so they always agree.
///
/// Two cautions. The reference clips are small and noisy, so these limits are on the lenient
/// side for sharp phone video. And every reference swing is a good one: nothing here has been
/// checked against amateur faults yet.
enum Reference {
    struct Band: Sendable {
        /// The middle professional.
        var typical: Double
        var watchBelow: Double? = nil
        var faultBelow: Double? = nil
        var watchAbove: Double? = nil
        var faultAbove: Double? = nil

        func severity(_ v: Double) -> Severity {
            if let f = faultBelow, v < f { return .fault }
            if let f = faultAbove, v > f { return .fault }
            if let w = watchBelow, v < w { return .watch }
            if let w = watchAbove, v > w { return .watch }
            return .good
        }

        /// The "fine" range for drawing on a chart. A side with no limit uses the value given.
        func range(openLow: Double, openHigh: Double) -> ClosedRange<Double> {
            (watchBelow ?? openLow)...(watchAbove ?? openHigh)
        }
    }

    // MARK: Both camera angles

    /// Backswing time divided by downswing time. Professionals: middle 3.3, nearly all 2.4 to 5.5.
    /// One swing's reading is only good to about 15%, so the band is wide on purpose; what
    /// separates good players is how little this changes from swing to swing.
    static let tempo = Band(typical: 3.3, watchBelow: 2.4, watchAbove: 5.5)

    /// Head travel from address to impact, % of torso length. Professionals: middle 21.
    /// Most of that is the head sinking, which is normal.
    static let headTravel = Band(typical: 21, watchAbove: 38, faultAbove: 47)

    /// How long the hands stay near the top (within a tenth of a torso length of their highest
    /// point), as % of the time from takeaway to impact. Professionals: middle 14, nearly all
    /// between 7 and 22; in real time that is about 0.16 s. Shown with this range, never graded:
    /// the same player repeats it closely, but nothing says a short or long pause is a fault.
    static let topPauseShare = Band(typical: 14, watchBelow: 7, watchAbove: 22)

    // MARK: Down the line

    /// Hands coming down outside (+) the path they went back on, % of torso length ("over the
    /// top"). Professionals: middle 9, nearly all between -24 and 41: their hands come down a
    /// little outside too, so only a shift beyond nearly all of them counts. One swing's reading
    /// is only good to about 10, so there is no "fault" level.
    static let handPathOutside = Band(typical: 9, watchAbove: 40)

    /// Forward bend at address in degrees, as this app measures it (hip-to-shoulder line against
    /// vertical). Professionals: middle 29 (about 28 with a driver, 34 with an iron).
    static let spineAtAddress = Band(typical: 29, watchBelow: 20, watchAbove: 42)

    /// Forward bend at impact minus address, degrees. Professionals: middle -3.
    static let postureChange = Band(typical: -3, watchBelow: -11, faultBelow: -16)

    /// Hips moving toward the ball by impact, % of torso length. Professionals: middle +1.
    static let hipsTowardBall = Band(typical: 1, watchAbove: 12, faultAbove: 20)

    /// Head higher (+) or lower (-) at impact than at address, % of torso length.
    /// Professionals: middle -16 (the head sinks); almost none finish higher than they started.
    static let headRise = Band(typical: -16, watchBelow: -36, watchAbove: 5, faultAbove: 12)

    // MARK: Face-on

    /// Hips sliding away from the target by the top, % of torso length. Professionals: middle 6.
    static let sway = Band(typical: 6, watchAbove: 18, faultAbove: 28)

    /// Hips moved toward the target by impact, % of torso length. Professionals: middle 15.
    static let hipShiftAtImpact = Band(typical: 15, watchBelow: 0)

    /// Head moved toward the target by impact, % of torso length. Professionals: middle -10
    /// (the head stays behind where it started).
    static let headTowardTarget = Band(typical: -10, watchAbove: 15)

    // MARK: The head, judged as one thing

    enum HeadIssue: Sendable { case none, lifting, travelling, dropping }

    /// The worst thing the head did. `rise` is only trustworthy down the line; pass nil face-on.
    /// Lifting matters most, then a lot of travel in any direction, then sinking unusually far.
    static func head(travel: Double?, rise: Double?) -> (severity: Severity, issue: HeadIssue) {
        if let rise, let limit = headRise.watchAbove, rise > limit { return (headRise.severity(rise), .lifting) }
        if let travel, headTravel.severity(travel) != .good { return (headTravel.severity(travel), .travelling) }
        if let rise, headRise.severity(rise) != .good { return (.watch, .dropping) }
        return (.good, .none)
    }

    // MARK: Not yet checked against reference swings

    /// Shaft steeper (+) coming down than going back, degrees. Club tracking is experimental and
    /// was not run on the reference swings, so this limit is still a rule of thumb.
    static let clubSteepening = Band(typical: 0, watchAbove: 8)

    // MARK: Real-time durations (seconds), for wording only

    /// Takeaway to impact for the middle half of professionals, and their usual downswing.
    static let swingSeconds = 1.0...1.3
    static let downswingSeconds = 0.2...0.3
}
