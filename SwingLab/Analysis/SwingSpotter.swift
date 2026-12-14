import Foundation

/// Range mode's way of noticing "that was a swing" while the camera is running, from where the
/// hands are in each picture: low (address), then up near the shoulders (backswing), then
/// quickly back down (downswing) and up again (follow-through). Pure logic, so the real-swing
/// check can replay the reference swings through it (`Tools/baseline/evaluate`). The numbers
/// below were chosen on those swings; see "Spotting a swing" in README.md.
struct SwingSpotter {
    /// Where the hands are in one picture, against the body they belong to.
    struct Reading {
        var low: Bool
        var high: Bool
        /// How high the hands are: 0 at hip height, 1 at shoulder height.
        var height: Double
        /// Shoulders to hips, as a share of the picture's height.
        var torso: Double
        var hipsY: Double
        /// Nil when neither hip was found.
        var hipsX: Double?
    }

    struct Swing: Equatable {
        /// When the hands first reached shoulder height on the way back.
        var firstHigh: Double
        /// When they were first seen back down: a picture or two before impact.
        var impact: Double
    }

    enum Phase: Equatable {
        case waiting                                    // haven't seen an address position yet
        case ready                                      // hands low: could start a swing
        case up(firstHigh: Double, lastHigh: Double)    // hands near shoulder height
        /// Hands dropped fast at `at`: a swing if they go on up into a follow-through. `highFor`
        /// is how long they have been seen high since, `last` the time of the picture before.
        case down(firstHigh: Double, at: Double, highFor: Double, last: Double)
        case hit(Swing)                                 // hands came down fast: that was a swing
    }

    /// The hands count as low below this far above the hips, in torso lengths.
    static let lowAboveHips = 0.15
    /// And as high above this far below the shoulders, in torso lengths.
    static let highBelowShoulders = 0.3
    /// A real downswing gets from shoulder height to hip height in about 0.1-0.2 s. This lets
    /// slower swings through but rejects lowering the club or a lazy rehearsal.
    static let downWithin = 0.3
    /// Near impact the hands as the tracker sees them often stay a little above the hips, and
    /// only for a picture or two (waiting for "low" missed one face-on reference swing in
    /// seven). So a drop to below this height (0 hips, 1 shoulders) counts as "came down".
    static let droppedBelow = 0.3
    /// The tracker sometimes puts the wrists somewhere else for a picture or two, which looks
    /// like hands going up or coming down. Two things tell a swing from that. The hands were up
    /// for at least a moment before the drop (the professionals: a quarter of a second or more),
    /// and not held there, as with a club resting on a shoulder ... The moment is counted from
    /// the first picture with the hands up to the first with them down again, so a phone that
    /// only manages ten pictures a second isn't asked for three of them where two will do.
    static let backswingAtLeast = 0.16
    static let backswingAtMost = 2.0
    /// ... and within `followThroughWithin` of the drop they are seen up again for `finishHeld`
    /// in all (a follow-through).
    static let followThroughWithin = 0.8
    static let finishHeld = 0.1
    /// One picture stands for no more time than this, however long the next one took to come.
    static let longestLook = 0.1
    /// How long after impact the swing is handed over, so the clip holds the follow-through.
    static let afterImpact = 1.2
    /// How long the recording must already have been running when the hands first went up for
    /// the clip to hold the address position and the takeaway. On the reference swings the hands
    /// reach that height 0.6 to 0.7 s after the takeaway, and within 1.4 s in nearly all.
    static let leadNeeded = 1.5
    /// A body smaller than this share of the picture's height is too far away to judge.
    static let smallestTorso = 0.05

    private(set) var phase: Phase = .waiting
    /// Times the hands went up and didn't come down as a swing. For Diagnostics.
    private(set) var handsUpNoSwing = 0

    /// True from the hands going up until the swing is handed over.
    var midSwing: Bool {
        switch phase {
        case .up, .down, .hit: return true
        default: return false
        }
    }

    var sawImpact: Bool {
        if case .hit = phase { return true }
        return false
    }

    /// Reads one picture's joints. Nil when the wrists, shoulders or hips can't be seen, or the
    /// body is too small in the picture.
    static func reading(_ joints: [String: JointPoint]?) -> Reading? {
        guard let joints else { return nil }
        func mean(_ names: [Joint], _ value: (JointPoint) -> Double) -> Double? {
            let found = names.compactMap { name -> Double? in
                guard let p = joints[name.rawValue], p.c > 0.15 else { return nil }
                return value(p)
            }
            return found.isEmpty ? nil : found.reduce(0, +) / Double(found.count)
        }
        guard let hands = mean([.leftWrist, .rightWrist], { $0.y }),
              let shoulders = mean([.leftShoulder, .rightShoulder], { $0.y }),
              let hips = mean([.leftHip, .rightHip], { $0.y }) else { return nil }
        let torso = hips - shoulders
        guard torso > smallestTorso else { return nil }
        return Reading(low: hands > hips - lowAboveHips * torso,
                       high: hands < shoulders + highBelowShoulders * torso,
                       height: (hips - hands) / torso, torso: torso, hipsY: hips, hipsX: mean([.leftHip, .rightHip], { $0.x }))
    }

    /// Forget what the hands did: somebody else is being watched now, or a new recording began.
    mutating func reset() {
        phase = .waiting
    }

    /// Give it each picture in turn (nil when nobody can be read). Returns the swing once, when
    /// it is complete: `afterImpact` seconds after the hands came down.
    mutating func step(_ reading: Reading?, t: Double) -> Swing? {
        let low = reading?.low ?? false
        let high = reading?.high ?? false
        switch phase {
        case .waiting:
            if low { phase = .ready }
        case .ready:
            if high { phase = .up(firstHigh: t, lastHigh: t) }
        case .up(let first, let last):
            if t - first > 8 {
                phase = .waiting                        // resting the club on a shoulder, not swinging
                handsUpNoSwing += 1
            } else if high {
                phase = .up(firstHigh: first, lastHigh: t)
            } else if let reading, reading.height < Self.droppedBelow {
                if (last - first) + min(t - last, Self.longestLook) < Self.backswingAtLeast {
                    // Up for a moment and down again: a waggle, or the tracker slipping. Still
                    // standing at the ball, so the next time the hands go up can be a swing.
                    phase = .ready
                } else if t - last < Self.downWithin, last - first <= Self.backswingAtMost {
                    phase = .down(firstHigh: first, at: t, highFor: 0, last: t)
                } else {
                    phase = low ? .ready : .waiting     // lowered slowly, or after being held up: not a swing
                    handsUpNoSwing += 1
                }
            } else if t - last > 3 {
                phase = .waiting
                handsUpNoSwing += 1
            }
        case .down(let first, let at, var highFor, let last):
            // Time is counted picture by picture, so a wrist lost for a picture or two in the
            // blur after impact doesn't matter.
            if high { highFor += min(t - last, Self.longestLook) }
            if highFor >= Self.finishHeld - 1e-9 {
                phase = .hit(Swing(firstHigh: first, impact: at))
            } else if t - at > Self.followThroughWithin {
                phase = low ? .ready : .waiting         // came down and stayed down: not a full swing
                handsUpNoSwing += 1
            } else {
                phase = .down(firstHigh: first, at: at, highFor: highFor, last: t)
            }
        case .hit(let swing):
            if t - swing.impact >= Self.afterImpact {
                phase = .waiting
                return swing
            }
        }
        return nil
    }
}
