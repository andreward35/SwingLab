import Foundation
#if canImport(CoreGraphics)
import CoreGraphics      // not on the Linux machines that run the checks; Foundation has the same types there
#endif

/// The body joints we keep from Vision's body-pose model.
enum Joint: String, CaseIterable, Codable, Sendable {
    case nose, neck
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case leftHip, rightHip, root
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle
}

/// A joint position, normalised 0...1 with the origin at the TOP-LEFT of the upright video.
struct JointPoint: Codable, Sendable {
    var x: Double
    var y: Double
    var c: Double   // confidence 0...1
}

struct PoseFrame: Codable, Sendable {
    var t: Double                       // seconds from the start of the video
    var joints: [String: JointPoint]    // keyed by Joint.rawValue

    func point(_ joint: Joint, minConfidence: Double = 0.15) -> CGPoint? {
        guard let p = joints[joint.rawValue], p.c >= minConfidence else { return nil }
        return CGPoint(x: p.x, y: p.y)
    }
}

struct PoseTrack: Codable, Sendable {
    var aspect: Double          // video width / height (upright)
    var frames: [PoseFrame]

    func index(nearest time: Double) -> Int? {
        guard !frames.isEmpty else { return nil }
        var lo = 0
        var hi = frames.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if frames[mid].t < time { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(frames[lo - 1].t - time) < abs(frames[lo].t - time) { return lo - 1 }
        return lo
    }

    func frame(nearest time: Double) -> PoseFrame? {
        guard let i = index(nearest: time) else { return nil }
        return frames[i]
    }
}

// MARK: - Club and ball tracking (experimental)

/// The club shaft in one frame: where the hands are, which way the shaft points, how long it looks.
struct ClubFrame: Codable, Sendable {
    var t: Double
    var hx: Double          // hands, normalised, top-left origin
    var hy: Double
    var angle: Double       // degrees, 0 = pointing right on screen, 90 = pointing down
    var length: Double      // in units of video height
    var conf: Double        // 0...1
}

struct ClubTrack: Codable, Sendable {
    var aspect: Double
    var frames: [ClubFrame]
    /// True only when the club head itself was found in the pictures (the trained detector).
    /// The motion method finds which way the shaft points but only guesses how long it is, so
    /// its `tip` is a point along the shaft, not the club head. On the first real phone clips
    /// that point stopped well short of the head and jumped about.
    var headSeen: Bool? = nil

    func frame(nearest time: Double) -> ClubFrame? {
        frames.min { abs($0.t - time) < abs($1.t - time) }
    }

    /// Clubhead position (normalised) for a frame.
    func tip(_ f: ClubFrame) -> CGPoint {
        let r = f.angle * .pi / 180
        return CGPoint(x: f.hx + cos(r) * f.length / aspect, y: f.hy + sin(r) * f.length)
    }
}

struct BallPoint: Codable, Sendable {
    var t: Double
    var x: Double
    var y: Double
}

struct BallTrack: Codable, Sendable {
    var points: [BallPoint]
}

// MARK: - 3D body pose

struct Pose3DFrame: Codable, Sendable {
    var t: Double
    /// Metres from the middle of the hips, as the camera sees the body: x across the picture,
    /// y up, z toward the camera.
    var joints: [String: [Float]]
    /// Where the middle of the hips is from the camera, same directions, when the request said.
    /// Across and up follow the picture; how far away (z) is a guess from the body's size.
    var hips: [Float]? = nil

    /// A joint as Apple's 3D request gives it, turned to how the camera sees it.
    ///
    /// The request describes the body in its own frame, where the hips always lie along x, so
    /// read as it comes the pelvis never turns. Which way the body faces is given apart, in
    /// the first three columns of the request's camera matrix (`turn`, each x, y, z). Its own
    /// "camera relative" positions leave that turn out. Settled on a cloud Mac by comparing
    /// with where the same joints are in the picture; the Swift tests hold those numbers.
    static func seenByCamera(_ own: [Float], turn: [[Float]]) -> [Float]? {
        guard own.count == 3, turn.count == 3, turn.allSatisfy({ $0.count == 3 }) else { return nil }
        var out: [Float] = [0, 0, 0]
        for axis in 0..<3 {
            out[axis] = turn[0][axis] * own[0] + turn[1][axis] * own[1] + turn[2][axis] * own[2]
        }
        return out
    }
}

struct Pose3DTrack: Codable, Sendable {
    var frames: [Pose3DFrame]
    /// Which body model made it: nil for the phone's own, which is also every track saved
    /// before there was a second one. What is worth showing differs (`Kinematics.shown`).
    var model: String? = nil

    /// The second body model (`BodyModel3D`): it sees the chest out-turn the hips.
    static let secondModel = "pose-landmarks"
    /// The phone's own model, used because the second one could not read this swing: saved so
    /// that the second one is not tried again each time the swing's 3D view is opened.
    static let ownModelAfterSecond = "phone-after-second"

    /// The lines of the figure, each between two joints.
    static let bones: [(String, String)] = [
        ("root", "spine"), ("spine", "centerShoulder"), ("centerShoulder", "centerHead"), ("centerHead", "topHead"),
        ("centerShoulder", "leftShoulder"), ("centerShoulder", "rightShoulder"),
        ("leftShoulder", "leftElbow"), ("leftElbow", "leftWrist"),
        ("rightShoulder", "rightElbow"), ("rightElbow", "rightWrist"),
        ("root", "leftHip"), ("root", "rightHip"),
        ("leftHip", "leftKnee"), ("leftKnee", "leftAnkle"),
        ("rightHip", "rightKnee"), ("rightKnee", "rightAnkle")
    ]

    /// The moments the 3D model is run at: sparse through the backswing, dense through the
    /// downswing, where the order of peak speeds is decided in a few hundredths of a second.
    static func sampleTimes(address: Double, top: Double, impact: Double) -> [Double] {
        var times: [Double] = []
        for k in 0..<24 { times.append(address + (top - address) * Double(k) / 24) }
        for k in 0..<40 { times.append(top + (impact - top) * Double(k) / 40) }
        let after = (impact - top) * 1.5
        for k in 0...14 { times.append(impact + after * Double(k) / 14) }
        return times
    }

    /// Feet and hands, which only the second body model gives: drawn when they are there.
    static let endings: [(String, String)] = [
        ("leftHeel", "leftToe"), ("rightHeel", "rightToe"), ("leftWrist", "leftHand"), ("rightWrist", "rightHand")
    ]

    /// Compass heading of the line from joint `a` to joint `b`, seen from above, in degrees.
    func heading(_ a: String, _ b: String, at i: Int) -> Double? {
        guard let p = frames[i].joints[a], let q = frames[i].joints[b], p.count == 3, q.count == 3 else { return nil }
        return Double(atan2(q[2] - p[2], q[0] - p[0])) * 180 / .pi
    }

    /// Rotation of that line since the first frame (address), unwrapped so it never jumps by 360.
    func turns(_ a: String, _ b: String) -> [Double?] {
        var out: [Double?] = []
        var base: Double?
        var previous = 0.0
        for i in frames.indices {
            guard let h = heading(a, b, at: i) else { out.append(nil); continue }
            if base == nil { base = h }
            var d = h - (base ?? h)
            while d - previous > 180 { d -= 360 }
            while d - previous < -180 { d += 360 }
            previous = d
            out.append(d)
        }
        return out
    }

    func index(nearest time: Double) -> Int? {
        guard !frames.isEmpty else { return nil }
        return frames.indices.min { abs(frames[$0].t - time) < abs(frames[$1].t - time) }
    }

    /// Where `time` falls among the pictures the model read: the one before, the one after and
    /// how far between them (0 to 1). Before the first or after the last it is that picture.
    func span(at time: Double) -> (from: Int, to: Int, share: Double)? {
        guard let first = frames.first, let last = frames.last else { return nil }
        if time <= first.t { return (0, 0, 0) }
        if time >= last.t { return (frames.count - 1, frames.count - 1, 0) }
        var low = 0, high = frames.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if frames[middle].t <= time { low = middle } else { high = middle }
        }
        let gap = frames[high].t - frames[low].t
        return (low, high, gap > 0 ? (time - frames[low].t) / gap : 0)
    }

    /// The body at any moment, so the figure can move with the video: each joint slid evenly
    /// from the picture before to the picture after.
    func frame(at time: Double) -> Pose3DFrame? {
        guard let place = span(at: time) else { return nil }
        let a = frames[place.from], b = frames[place.to]
        guard place.share > 0 else { return a }
        let share = Float(place.share)
        func slide(_ p: [Float], _ q: [Float]) -> [Float]? {
            guard p.count == 3, q.count == 3 else { return nil }
            return [p[0] + (q[0] - p[0]) * share, p[1] + (q[1] - p[1]) * share, p[2] + (q[2] - p[2]) * share]
        }
        var joints: [String: [Float]] = [:]
        for (name, p) in a.joints {
            if let q = b.joints[name], let between = slide(p, q) { joints[name] = between }
        }
        var hips: [Float]? = nil
        if let p = a.hips, let q = b.hips { hips = slide(p, q) }
        return Pose3DFrame(t: time, joints: joints, hips: hips)
    }
}
