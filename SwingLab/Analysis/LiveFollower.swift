import Foundation

/// Tells a golfer standing in one place, as over the ball, from one moving about between shots.
/// Range mode uses it to pick a moment to start a fresh recording that isn't the start of a swing.
struct Stillness {
    /// How far the hips may drift, as a share of torso length, and still be "in the same place".
    static let slack = 0.25
    /// Seconds in one place before it counts as standing still.
    static let settle = 1.5

    private var place: (x: Double, y: Double)?
    private var since = 0.0

    /// Give it the middle of the hips, with `x`, `y` and `torso` all in picture heights.
    /// Returns true once the hips have stayed in one place for `settle` seconds.
    mutating func update(x: Double, y: Double, torso: Double, t: Double) -> Bool {
        if let place, ((x - place.x) * (x - place.x) + (y - place.y) * (y - place.y)).squareRoot() <= Self.slack * torso {
            return t - since >= Self.settle
        }
        place = (x, y)
        since = t
        return false
    }
}

/// Decides, picture by picture, which person the live camera should be watching.
///
/// At a driving range there are golfers in the bays on either side, about the same size in the
/// picture as you are. Taking the biggest body in each picture flips between them, and the swing
/// watcher then sees one person's hands up and another's down. So one person is chosen and kept:
///
/// - To begin with, the person who is big *and* near the middle of the picture, which is where
///   the setup guide asks you to stand.
/// - After that the same person, picture after picture, by where they stand and how big they are.
/// - If they leave for a moment (hidden, or the tracker loses them in a fast swing) nobody else
///   is taken in their place; only after they have been gone a while is somebody new chosen.
/// - If somebody clearly better placed is there for a couple of seconds (you walk in after the
///   camera had settled on a neighbour), the choice moves to them, but never in mid-swing.
///
/// Pure maths, so it is tested on simulated crowds. Saved clips use `PersonPicker`, which can
/// look at the whole clip; this has to decide as the pictures arrive.
struct LiveFollower: Sendable {

    /// Seconds the followed person may be missing before somebody else is chosen.
    static let patience = 1.5
    /// Seconds somebody else must be clearly better placed before the choice moves to them.
    static let changeAfter = 2.0
    /// "Clearly better": this many times the followed person's score.
    static let clearlyBetter = 1.25
    /// The same person is never farther from where they last stood than this share of their height.
    /// A golfer's hips move far less than that between pictures; a neighbour stands farther away.
    static let reach = 0.15

    private struct Seen {
        var cx: Double          // centre, with x scaled so distances are true
        var cy: Double
        var height: Double
        var score: Double       // size times how near the middle of the picture
    }

    private var followed: Seen?
    private var lastSeen = 0.0
    private var betterSince: Double?

    /// Counted for the diagnostics record: how often the choice moved from one person to another.
    private(set) var changes = 0

    private static func describe(_ joints: [String: JointPoint], aspect: Double) -> Seen? {
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for p in joints.values {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        guard maxY > minY else { return nil }
        func pt(_ j: Joint) -> JointPoint? {
            guard let p = joints[j.rawValue], p.c >= 0.15 else { return nil }
            return p
        }
        // The hips barely move in a swing; the middle of the whole body does when the arms go up.
        var x = (minX + maxX) / 2
        var y = (minY + maxY) / 2
        if let l = pt(.leftHip), let r = pt(.rightHip) {
            x = (l.x + r.x) / 2
            y = (l.y + r.y) / 2
        } else if let hip = pt(.leftHip) ?? pt(.rightHip) ?? pt(.root) {
            x = hip.x
            y = hip.y
        }
        let height = maxY - minY
        // 1 in the middle of the picture, falling to a quarter at the edges.
        let centred = max(0.25, 1 - 2 * abs(x - 0.5))
        return Seen(cx: x * aspect, cy: y, height: height, score: height * centred)
    }

    /// The followed person's joints in this picture, or nil when they are not in it.
    ///
    /// - Parameters:
    ///   - bodies: everybody the tracker found in this picture.
    ///   - t: the picture's time in seconds.
    ///   - aspect: picture width divided by height.
    ///   - midSwing: true while a swing is under way; the choice doesn't move to somebody better
    ///     placed then (it still moves on once the followed person has been gone a while).
    mutating func follow(_ bodies: [[String: JointPoint]], t: Double, aspect: Double, midSwing: Bool = false) -> [String: JointPoint]? {
        let seen = bodies.map { Self.describe($0, aspect: aspect) }

        // Find the followed person among today's bodies: the nearest one of about the same size.
        var match: Int?
        if let person = followed {
            var nearest = Double.infinity
            for (i, body) in seen.enumerated() {
                guard let body else { continue }
                let d = ((body.cx - person.cx) * (body.cx - person.cx) + (body.cy - person.cy) * (body.cy - person.cy)).squareRoot()
                let ratio = body.height / person.height
                if d <= Self.reach * max(body.height, person.height), ratio > 0.5, ratio < 2, d < nearest {
                    nearest = d
                    match = i
                }
            }
        }

        // The best-placed of everybody else.
        var other: Int?
        for (i, body) in seen.enumerated() where i != match {
            guard let body else { continue }
            if body.score > (other.flatMap { seen[$0]?.score } ?? 0) { other = i }
        }

        if let match, let body = seen[match], let person = followed {
            // Size changes slowly; a half-seen body shouldn't shrink it at once.
            followed = Seen(cx: body.cx, cy: body.cy, height: 0.8 * person.height + 0.2 * body.height, score: body.score)
            lastSeen = t
            if let other, let challenger = seen[other], challenger.score > Self.clearlyBetter * body.score, !midSwing {
                if let since = betterSince {
                    if t - since >= Self.changeAfter { return take(other, seen, bodies, t) }
                } else {
                    betterSince = t
                }
            } else {
                betterSince = nil
            }
            return bodies[match]
        }

        // Nobody followed yet, or they have been gone long enough: choose afresh.
        if followed == nil || t - lastSeen > Self.patience {
            if let other { return take(other, seen, bodies, t) }
            followed = nil
        }
        return nil
    }

    private mutating func take(_ i: Int, _ seen: [Seen?], _ bodies: [[String: JointPoint]], _ t: Double) -> [String: JointPoint]? {
        guard let body = seen[i] else { return nil }
        if followed != nil { changes += 1 }
        followed = body
        lastSeen = t
        betterSince = nil
        return bodies[i]
    }
}
