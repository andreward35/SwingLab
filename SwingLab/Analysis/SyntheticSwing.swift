import Foundation
#if canImport(CoreGraphics)
import CoreGraphics      // not on the Linux machines that run the checks; Foundation has the same types there
#endif

/// Simulated swings with known timings. Used by the automated checks (Tools/swifttest)
/// and by the demo data the screenshot run loads. Not real video: invented, smooth motions
/// with adjustable tracking jitter.
struct SyntheticSwing {
    var fps = 60.0
    var rest = 1.0
    var back = 0.9
    var down = 0.3
    var follow = 0.45
    var hold = 1.0
    var noise = 0.003           // tracking jitter, as a fraction of frame height
    var waggle = false
    var practice = false        // a slow practice swing before the real one
    var earlyExtension = 0.0    // hips toward the ball by impact, in torso lengths
    var standUp = 0.0           // share of forward bend lost by impact
    var faceOn = false
    var sway = 0.0              // face-on only: hips away from target at the top, torso lengths
    var timeScale = 1.0         // 8 = eight-times slow motion
    var mirrored = false        // flip left-right: a left-handed golfer
    var cameraDrift = 0.0       // whole picture slides sideways by this much over the clip
    var topPause = 0.0          // extra time the hands hold still at the top, seconds
    var handsOutside = 0.0      // hands farther from the golfer coming down than going back, torso lengths at mid-swing
    var seed: UInt64 = 1

    struct Truth {
        var takeaway: Double
        var top: Double
        var impact: Double
        var tempo: Double { (top - takeaway) / (impact - top) }
    }

    static let aspect = 9.0 / 16.0

    private func ease(_ u: Double) -> Double { 0.5 - 0.5 * cos(.pi * max(0, min(1, u))) }

    func make() -> (track: PoseTrack, truth: Truth) {
        let aspect = Self.aspect
        var state = seed &* 6364136223846793005 &+ 1442695040888963407
        func uniform() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
        func gauss() -> Double {
            let u1 = max(uniform(), 1e-12)
            let u2 = uniform()
            return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
        }

        var segments: [(String, Double)] = []
        if practice { segments += [("rest", 0.6), ("back", 1.1), ("down", 0.9), ("follow", 0.6), ("lower", 0.8)] }
        if waggle { segments += [("rest", 0.4), ("waggle", 0.6)] }
        segments += [("rest", rest), ("back", back)]
        if topPause > 0 { segments.append(("pause", topPause)) }
        segments += [("down", down), ("follow", follow), ("hold", hold)]

        var timeline: [(String, Double)] = []
        var lastStart: [String: Int] = [:]
        for (name, duration) in segments {
            let n = max(1, Int((duration * fps).rounded()))
            lastStart[name] = timeline.count
            for k in 0..<n { timeline.append((name, Double(k) / Double(n))) }
        }
        func time(_ index: Int) -> Double { Double(index) / fps * timeScale }
        // With a hold at the top, the top is the middle of the hold.
        let topIndex = Double((lastStart["pause"] ?? lastStart["down"] ?? 0) + (lastStart["down"] ?? 0)) / 2
        let truth = Truth(takeaway: time(lastStart["back"] ?? 0),
                          top: topIndex / fps * timeScale,
                          impact: time(lastStart["follow"] ?? 0))

        let address = (x: 0.60, y: 0.63)
        let top = (x: 0.38, y: 0.27)
        let finish = (x: 0.36, y: 0.24)
        var frames: [PoseFrame] = []

        for (index, (name, u)) in timeline.enumerated() {
            var hands = address
            var progDown = 0.0
            var backProg = 0.0
            switch name {
            case "waggle":
                hands = (address.x + 0.02 * sin(u * 4 * .pi), address.y - 0.03 * abs(sin(u * 2 * .pi)))
            case "back":
                // Real backswings start gently: in the professional reference swings the arms and
                // shoulders have only just visibly moved about 30% of the way through (25% seen
                // face-on). These exponents give the simulated swing the same slow start.
                let e = ease(pow(u, faceOn ? 1.21 : 1.385))
                backProg = e
                hands = (address.x + (top.x - address.x) * e - 0.05 * sin(.pi * e), address.y + (top.y - address.y) * e)
            case "pause":
                backProg = 1
                hands = top
            case "down":
                let e = u * u
                progDown = e
                backProg = 1 - u
                let bow = -0.02 + handsOutside * 0.2 / aspect
                hands = (top.x + (address.x - top.x) * e + bow * sin(.pi * e), top.y + (address.y - top.y) * e)
            case "follow":
                let e = 1 - (1 - u) * (1 - u)
                progDown = 1
                hands = (address.x + (finish.x - address.x) * e, address.y + (finish.y - address.y) * e)
            case "hold":
                progDown = 1
                hands = finish
            case "lower":
                let e = ease(u)
                hands = (finish.x + (address.x - finish.x) * e, finish.y + (address.y - finish.y) * e)
            default:
                break
            }

            var hipX = 0.46 + (earlyExtension * 0.2 / aspect) * progDown
            var shoulderX: Double
            var shoulderY: Double
            if faceOn {
                hipX = 0.5 - (sway * 0.2 / aspect) * backProg
                shoulderX = hipX
                shoulderY = 0.35
            } else {
                let lean = 0.13 * (1 - standUp * progDown)
                shoulderX = hipX + lean / aspect
                shoulderY = 0.55 - 0.2 * cos(asin(min(1, lean / 0.2)))
            }
            let half = faceOn ? 0.09 : 0.01
            let raw: [(Joint, Double, Double)] = [
                (.leftShoulder, shoulderX - half, shoulderY), (.rightShoulder, shoulderX + half, shoulderY),
                (.neck, shoulderX, shoulderY - 0.01), (.nose, shoulderX + (faceOn ? 0 : 0.03), shoulderY - 0.07),
                (.leftHip, hipX - half * 0.8, 0.55), (.rightHip, hipX + half * 0.8, 0.55), (.root, hipX, 0.55),
                (.leftWrist, hands.x - 0.005, hands.y), (.rightWrist, hands.x + 0.005, hands.y),
                (.leftElbow, (shoulderX + hands.x) / 2 - 0.02, (shoulderY + hands.y) / 2),
                (.rightElbow, (shoulderX + hands.x) / 2 + 0.02, (shoulderY + hands.y) / 2 + 0.01),
                (.leftKnee, hipX - half + 0.04, 0.73), (.rightKnee, hipX + half + 0.05, 0.73),
                (.leftAnkle, 0.44 - half, 0.90), (.rightAnkle, 0.46 + half, 0.90)
            ]
            var joints: [String: JointPoint] = [:]
            for (joint, x, y) in raw {
                let drift = cameraDrift * Double(index) / Double(max(1, timeline.count - 1))
                let shown = (mirrored ? 1 - x : x) + drift
                joints[joint.rawValue] = JointPoint(x: shown + gauss() * noise, y: y + gauss() * noise, c: 0.9)
            }
            frames.append(PoseFrame(t: time(index), joints: joints))
        }
        return (PoseTrack(aspect: aspect, frames: frames), truth)
    }
}
