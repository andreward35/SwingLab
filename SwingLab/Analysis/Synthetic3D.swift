import Foundation

/// A made-up swing in 3D, for the simulator's demo swings and the tests: a whole skeleton as
/// the camera would see it from down the line (x toward the ball, y up, z toward the camera,
/// the target away from the camera). A textbook turn: 45 degrees of pelvis and 90 of chest at
/// the top, pelvis leading the chest down. Not measured from anyone.
enum Synthetic3D {
    static let pelvisAtTop = 45.0
    static let chestAtTop = 90.0
    static let forwardBend = 35.0

    static func track(address: Double, top: Double, impact: Double) -> Pose3DTrack {
        let times = Pose3DTrack.sampleTimes(address: address, top: top, impact: impact)
        return Pose3DTrack(frames: times.map { frame(at: $0, address: address, top: top, impact: impact) })
    }

    private static func ease(_ u: Double, centre: Double, width: Double = 0.15) -> Double {
        func s(_ x: Double) -> Double { 1 / (1 + exp(-x)) }
        return (s((u - centre) / width) - s(-centre / width)) / (s((1 - centre) / width) - s(-centre / width))
    }

    static func frame(at t: Double, address: Double, top: Double, impact: Double) -> Pose3DFrame {
        // How far round the pelvis and chest are, and how far along their path the hands are
        // (0 at address, 1 at the top, back to 0 at impact, then on to -1 at the finish).
        var pelvis = 0.0, chest = 0.0, hands = 0.0
        let after = (impact - top) * 1.5
        if t <= top {
            let u = max(0, min(1, (t - address) / max(1e-9, top - address)))
            let e = 0.5 - 0.5 * cos(.pi * u)
            pelvis = pelvisAtTop * e
            chest = chestAtTop * e
            hands = e
        } else if t <= impact {
            let u = (t - top) / max(1e-9, impact - top)
            pelvis = pelvisAtTop - 85 * ease(u, centre: 0.4)
            chest = chestAtTop - 120 * ease(u, centre: 0.6)
            hands = 1 - ease(u, centre: 0.8)
        } else {
            let u = min(1, (t - impact) / max(1e-9, after))
            let e = sin(.pi / 2 * u)
            pelvis = (pelvisAtTop - 85) - 40 * e
            chest = (chestAtTop - 120) - 70 * e
            hands = -e
        }

        typealias V = (x: Double, y: Double, z: Double)
        func add(_ a: V, _ b: V) -> V { (a.x + b.x, a.y + b.y, a.z + b.z) }
        func scaled(_ a: V, _ k: Double) -> V { (a.x * k, a.y * k, a.z * k) }
        func mix(_ a: V, _ b: V, _ k: Double) -> V { add(scaled(a, 1 - k), scaled(b, k)) }
        func cross(_ a: V, _ b: V) -> V { (a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
        func dot(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
        /// `v` turned about the unit line `axis` by `degrees`, away from the target when positive.
        func turned(_ v: V, about axis: V, degrees: Double) -> V {
            let a = -degrees * .pi / 180
            let c = cross(axis, v)
            let along = dot(axis, v) * (1 - cos(a))
            return add(add(scaled(v, cos(a)), scaled(c, sin(a))), scaled(axis, along))
        }

        let bend = forwardBend * .pi / 180
        let up: V = (0, 1, 0)
        let spineLine: V = (sin(bend), cos(bend), 0)
        let neckLine: V = (sin(bend * 0.6), cos(bend * 0.6), 0)
        let towardTarget: V = (0, 0, -1)                  // the lead side at address

        let hipSide = turned(towardTarget, about: up, degrees: pelvis)
        let leftHip = scaled(hipSide, 0.156), rightHip = scaled(hipSide, -0.156)
        let chestCentre = scaled(spineLine, 0.50)
        let shoulderSide = turned(towardTarget, about: spineLine, degrees: chest)
        let leftShoulder = add(chestCentre, scaled(shoulderSide, 0.19))
        let rightShoulder = add(chestCentre, scaled(shoulderSide, -0.19))
        let head = add(chestCentre, scaled(neckLine, 0.15))

        // Feet stay planted; knees sit between hip and foot, a little toward the ball.
        let leftAnkle: V = (-0.04, -0.86, -0.20), rightAnkle: V = (-0.04, -0.86, 0.20)
        let leftKnee = add(mix(leftHip, leftAnkle, 0.5), (0.09, 0, 0))
        let rightKnee = add(mix(rightHip, rightAnkle, 0.5), (0.09, 0, 0))

        // The hands: from in front of the thighs, up round the trail side to above the trail
        // shoulder, and through to the same height on the lead side.
        let low: V = (0.30, -0.05, 0)
        func arc(_ k: Double, side: Double) -> V {
            let halfway: V = (0.20, 0.25, 0.42 * side)
            let high: V = (0.04, 0.74, 0.28 * side)
            let a = mix(low, halfway, k), b = mix(halfway, high, k)
            return mix(a, b, k)
        }
        let hand = hands >= 0 ? arc(hands, side: 1) : arc(-hands, side: -1)
        let leftWrist = add(hand, (0, 0, -0.03)), rightWrist = add(hand, (0, 0, 0.03))
        let leftElbow = add(mix(leftShoulder, leftWrist, 0.5), (0.02, -0.06, 0))
        let rightElbow = add(mix(rightShoulder, rightWrist, 0.5), (0.02, -0.06, 0))

        // Feet toward the ball, and hands a little past the wrists along the forearms.
        func sole(_ ankle: V, _ along: Double) -> V { add(ankle, (along, -0.045, 0)) }
        func palm(_ wrist: V, _ elbow: V) -> V {
            let arm: V = (wrist.x - elbow.x, wrist.y - elbow.y, wrist.z - elbow.z)
            let length = max(1e-9, dot(arm, arm).squareRoot())
            return add(wrist, scaled(arm, 0.08 / length))
        }

        func f(_ v: V) -> [Float] { [Float(v.x), Float(v.y), Float(v.z)] }
        return Pose3DFrame(t: t, joints: [
            "root": [0, 0, 0], "spine": f(scaled(spineLine, 0.25)), "centerShoulder": f(chestCentre),
            "centerHead": f(head), "topHead": f(add(head, scaled(neckLine, 0.11))),
            "leftShoulder": f(leftShoulder), "rightShoulder": f(rightShoulder),
            "leftElbow": f(leftElbow), "rightElbow": f(rightElbow),
            "leftWrist": f(leftWrist), "rightWrist": f(rightWrist),
            "leftHip": f(leftHip), "rightHip": f(rightHip),
            "leftKnee": f(leftKnee), "rightKnee": f(rightKnee),
            "leftAnkle": f(leftAnkle), "rightAnkle": f(rightAnkle),
            "leftHeel": f(sole(leftAnkle, -0.05)), "rightHeel": f(sole(rightAnkle, -0.05)),
            "leftToe": f(sole(leftAnkle, 0.17)), "rightToe": f(sole(rightAnkle, 0.17)),
            "leftHand": f(palm(leftWrist, leftElbow)), "rightHand": f(palm(rightWrist, rightElbow))
        ], hips: [0, 0, -3.5])
    }
}
