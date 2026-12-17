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
        /// Tighter limits for the middle swing of a whole session (see "Session limits" below).
        var sessionBelow: Double? = nil
        var sessionAbove: Double? = nil

        func severity(_ v: Double) -> Severity {
            if let f = faultBelow, v < f { return .fault }
            if let f = faultAbove, v > f { return .fault }
            if let w = watchBelow, v < w { return .watch }
            if let w = watchAbove, v > w { return .watch }
            return .good
        }

        /// Whether a session's middle value is on the far side of what professionals average.
        func leans(_ sessionMiddle: Double) -> Bool {
            if let s = sessionBelow, sessionMiddle < s { return true }
            if let s = sessionAbove, sessionMiddle > s { return true }
            return false
        }

        /// How far past the session limit, as a share of the gap to the one-swing limit (1 = at
        /// the one-swing limit). For choosing the most pronounced of several.
        func leanAmount(_ sessionMiddle: Double) -> Double {
            if let s = sessionBelow, sessionMiddle < s { return (s - sessionMiddle) / max(0.001, s - (watchBelow ?? s - 1)) }
            if let s = sessionAbove, sessionMiddle > s { return (sessionMiddle - s) / max(0.001, (watchAbove ?? s + 1) - s) }
            return 0
        }

        /// The limits to draw on a chart: only the sides that have one. A side with no limit
        /// gets no line, so a chart never shows a line the feedback does not use.
        var chartLines: [Double] {
            [watchBelow, watchAbove].compactMap { $0 }
        }

        /// What a chart says its dashed lines are. Nil when there is nothing to draw.
        var chartNote: String? {
            switch (watchBelow, watchAbove) {
            case (nil, nil): return nil
            case (_?, _?): return "Dashed lines: nearly all the professionals' swings fall between them."
            case (nil, _?): return "Dashed line: nearly all the professionals' swings stay under it."
            case (_?, nil): return "Dashed line: nearly all the professionals' swings stay above it."
            }
        }
    }

    // MARK: Session limits
    //
    // One swing's limits sit beyond what nearly all professionals do on any one swing, and that
    // spread is partly noise: the same professional reads a few percent differently from clip to
    // clip. The middle swing of a session is steadier, so it can be held to a tighter line: where
    // nine in ten professionals' own session averages fall (for tempo, nineteen in twenty either
    // side). Worked out by drawing sessions from the reference swings: each professional's own
    // level plus the clip-to-clip scatter. Past that line is a "tendency", never a fault, and it
    // is only said in the session summary, with at least `sessionSwingsNeeded` measured swings.
    // About one professional session in ten would hear it for any one measurement.
    static let sessionSwingsNeeded = 5

    /// Tempo is each golfer's own: what separates good players is how little it changes, not
    /// where it sits. A session's tempo counts as steady when its swing-to-swing spread is under
    /// this share of its middle value. Three in four professionals' own sets of clips vary less
    /// than 16%, and one reading is only good to about 15%. A steady tempo outside the
    /// professionals' range is shown, never made the thing to work on.
    static let tempoSteadyWithin = 0.18

    /// One swing's tempo is "off your usual rhythm" only when it differs from the golfer's own
    /// usual by more than this share. Measured on the professionals' own sets of clips, down
    /// the line: 16% of single swings read more than 18% from the player's middle value, and 8%
    /// more than 25%, much of it the reading and not the swing. So the session's steadiness
    /// limit is too tight for one swing; this one is said about one swing in twelve of theirs.
    static let tempoOffUsual = 0.25

    // MARK: Both camera angles

    /// Backswing time divided by downswing time. Professionals: middle 3.3, nearly all 2.4 to 5.5.
    /// One swing's reading is only good to about 15%, so the band is wide on purpose; what
    /// separates good players is how little this changes from swing to swing.
    static let tempo = Band(typical: 3.3, watchBelow: 2.4, watchAbove: 5.5, sessionBelow: 2.6, sessionAbove: 5.0)

    /// Head travel from address to impact, % of torso length. Professionals: middle 21.
    /// Most of that is the head sinking, which is normal.
    static let headTravel = Band(typical: 21, watchAbove: 38, faultAbove: 47, sessionAbove: 32)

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
    static let handPathOutside = Band(typical: 9, watchAbove: 40, sessionAbove: 28)

    /// Forward bend at address in degrees, as this app measures it (hip-to-shoulder line against
    /// vertical). Professionals: middle 29 (about 28 with a driver, 34 with an iron).
    static let spineAtAddress = Band(typical: 29, watchBelow: 20, watchAbove: 42)

    /// Forward bend at impact minus address, degrees. Professionals: middle -3.
    static let postureChange = Band(typical: -3, watchBelow: -11, faultBelow: -16, sessionBelow: -9.5)

    /// Hips moving toward the ball by impact, % of torso length. Professionals: middle +1.
    static let hipsTowardBall = Band(typical: 1, watchAbove: 12, faultAbove: 20, sessionAbove: 10)

    /// Head higher (+) or lower (-) at impact than at address, % of torso length.
    /// Professionals: middle -16 (the head sinks); almost none finish higher than they started.
    static let headRise = Band(typical: -16, watchBelow: -36, watchAbove: 5, faultAbove: 12)

    // MARK: Face-on

    /// Hips sliding away from the target by the top, % of torso length. Professionals: middle 6.
    static let sway = Band(typical: 6, watchAbove: 18, faultAbove: 28, sessionAbove: 13)

    /// Hips moved toward the target by impact, % of torso length. Professionals: middle 15.
    static let hipShiftAtImpact = Band(typical: 15, watchBelow: 0, sessionBelow: 8)

    /// Head moved toward the target by impact, % of torso length. Professionals: middle -10
    /// (the head stays behind where it started).
    static let headTowardTarget = Band(typical: -10, watchAbove: 15)

    // MARK: The head, judged as one thing

    enum HeadIssue: Sendable { case none, lifting, travelling, dropping }

    /// The worst thing the head did. `rise` is only trustworthy down the line; pass nil face-on.
    /// Lifting matters most, then a lot of travel in any direction, then sinking unusually far.
    static func head(travel: Double?, rise: Double?) -> (severity: Severity, issue: HeadIssue) {
        if let rise, let limit = headRise.watchAbove, rise > limit { return (headRise.severity(rise), .lifting) }
        // A head that moves is not a fault in itself (theirs move too), so travel past the
        // professionals' range is something to watch at most. Lifting is the one thing graded.
        if let travel, headTravel.severity(travel) != .good { return (.watch, .travelling) }
        if let rise, headRise.severity(rise) != .good { return (.watch, .dropping) }
        return (.good, .none)
    }

    // MARK: A picture that moved

    // Two signs that the picture itself moved between address and impact (a camera knocked or
    // panned, a clip zoomed part-way, a screen recording whose picture changes size). Either
    // one makes the app leave out everything measured from where the head, hips and hands are;
    // angles and tempo are not changed by a picture that moves, so they stay. The first real
    // screen recording zoomed by a tenth as its buttons hid, and its head read as lifting 13%
    // of the torso when it had not.

    /// How far the feet may seem to move, as a share of the torso. A golfer's feet are planted
    /// until impact: on three steady phone clips they read 0.04 to 0.06, on the screen
    /// recording 0.30. On the small broadcast pictures of the reference swings, where cameras
    /// do pan, 99 in 100 down the line are under 0.25.
    static let pictureMoved = 0.25
    /// How much shins, thighs and torso may all grow, or all shrink, together. A body that
    /// moves changes them different ways; only the picture changes them all one way. Steady
    /// phone clips read 0 to 0.015, the screen recording 0.08, and 19 in 20 reference swings
    /// are under 0.04.
    static let pictureResized = 0.05
    /// Either has to last this long (seconds), so one bad look at the body does not count.
    static let pictureMovedFor = 0.1

    // MARK: Not yet checked against reference swings

    /// Shaft steeper (+) coming down than going back, degrees. Shown, not judged: club tracking
    /// is experimental and was never run on the reference swings, so there is no professional
    /// range to hold it to. A rule-of-thumb limit of 8 was remarked on in three of the first
    /// four real clips (25 to 29 degrees), which says more about the limit than the swings.
    static let clubSteepening = Band(typical: 0)

    // MARK: Real-time durations (seconds), for wording only

    /// Takeaway to impact for the middle half of professionals, and their usual downswing.
    static let swingSeconds = 1.0...1.3
    static let downswingSeconds = 0.2...0.3
}
