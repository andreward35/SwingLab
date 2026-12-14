import Foundation

/// What the live camera view tells the golfer while they set the phone up, before any swing.
///
/// Two things spoil a measurement before the swing starts: a golfer who is cut off, tiny or
/// crammed against the top of the picture, and a phone that leans to one side (every degree of
/// lean is a degree of error in posture). Pure maths, so it is tested without a camera.
enum SetupGuide {

    /// Where the golfer should stand, as fractions of the picture (origin top-left).
    static let zoneLeft = 0.15
    static let zoneRight = 0.85
    static let zoneTop = 0.12
    static let zoneBottom = 0.95

    /// Head-to-ankle height, as a share of the picture height, that tracks well and leaves room.
    static let smallestBody = 0.40
    static let biggestBody = 0.80

    /// Sideways lean of the phone, in degrees, that starts to matter for posture angles.
    static let sideLimit = 3.0
    /// Backward or forward tip that distorts the picture enough to mention.
    static let backLimit = 20.0

    enum Framing: Equatable {
        case nobody         // no one found in the picture
        case cutOff         // head, feet or a side is out of the picture
        case tooFar         // the golfer is small: tracking gets unreliable
        case tooClose       // no room above the head or below the feet for the swing
        case offCentre      // standing near an edge
        case good
    }

    static func framing(_ frame: PoseFrame?) -> Framing {
        guard let frame, let head = frame.point(.nose) ?? frame.point(.neck) else { return .nobody }
        let needed: [Joint] = [.leftAnkle, .rightAnkle, .leftShoulder, .rightShoulder]
        var feet = 0.0
        var middle = 0.0
        for joint in needed {
            guard let p = frame.point(joint), p.x > 0.03, p.x < 0.97, p.y < 0.97 else { return .cutOff }
            if joint == .leftAnkle || joint == .rightAnkle { feet = max(feet, Double(p.y)) }
            if joint == .leftShoulder || joint == .rightShoulder { middle += Double(p.x) / 2 }
        }
        guard head.y > 0.04 else { return .cutOff }
        let height = feet - Double(head.y)
        if height < smallestBody { return .tooFar }
        if height > biggestBody || Double(head.y) < zoneTop { return .tooClose }
        if middle < 0.25 || middle > 0.75 { return .offCentre }
        return .good
    }

    static func message(for framing: Framing) -> String? {
        switch framing {
        case .nobody: return "Step into the picture."
        case .cutOff: return "Stand so your whole body is in the picture, head to feet."
        case .tooFar: return "You're small in the picture. Bring the phone closer."
        case .tooClose: return "Too close. Move the phone back so there is room above your head."
        case .offCentre: return "Stand nearer the middle of the picture."
        case .good: return nil
        }
    }

    /// How far the phone leans, in degrees, from the pull of gravity as the phone reports it
    /// (x to the phone's right, y to its top, z out of the screen; upright portrait is 0, -1, 0).
    /// `side` is positive when the top leans to the right; `back` is positive when the screen
    /// tips up toward the sky.
    static func lean(gravityX x: Double, gravityY y: Double, gravityZ z: Double) -> (side: Double, back: Double) {
        let side = atan2(x, -y) * 180 / .pi
        let back = -asin(max(-1, min(1, z))) * 180 / .pi
        return (side, back)
    }

    static func message(side: Double, back: Double) -> String? {
        if abs(side) > sideLimit {
            return String(format: "The phone leans %.0f° to one side. Straighten it, or posture angles will be off.", abs(side))
        }
        if abs(back) > backLimit {
            return back > 0 ? "The phone is tipped back a lot. Stand it more upright."
                            : "The phone is tipped forward a lot. Stand it more upright."
        }
        return nil
    }
}
