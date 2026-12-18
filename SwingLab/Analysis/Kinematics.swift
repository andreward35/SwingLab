import Foundation

/// Body angles at one moment, in degrees. Turn is measured from address; positive = turned
/// away from the target (backswing direction), negative = open toward the target.
struct BodyAngles {
    var pelvisTurn: Double?
    var chestTurn: Double?
    var xFactor: Double?        // chest turn minus pelvis turn
    var chestBend: Double?      // forward bend of the spine
    var sideBend: Double?       // sideways tilt of the spine (positive = toward the golfer's right)
}

/// The order in which pelvis, chest and hands reach top speed in the downswing.
/// Motion-capture studies of good players find pelvis first, then chest, then arms and club.
struct KinematicSequence {
    struct Sample: Identifiable {
        var id: Int
        var t: Double
        var pelvis: Double      // each as a percentage of its own peak
        var chest: Double
        var hands: Double
    }
    var pelvisPeakTime: Double
    var chestPeakTime: Double
    var handsPeakTime: Double
    var pelvisPeak: Double      // degrees per second
    var chestPeak: Double       // degrees per second
    var handsPeak: Double       // metres per second, relative to the hips
    var samples: [Sample]

    var order: [String] {
        [("Pelvis", pelvisPeakTime), ("Chest", chestPeakTime), ("Hands", handsPeakTime)]
            .sorted { $0.1 < $1.1 }
            .map { $0.0 }
    }
    var isProximalToDistal: Bool { pelvisPeakTime <= chestPeakTime && chestPeakTime <= handsPeakTime }
}

/// A number the 3D body model can be asked for.
enum BodyNumber: String, CaseIterable {
    case forwardBend, pelvisTurnAtTop, pelvisTurnAtImpact, chestTurn, chestMinusPelvis, sideBend, sequence
}

enum Kinematics {

    /// The 3D numbers worth showing, decided by reading Apple's body model on 300 professional
    /// swings, 150 from each camera angle (`Tools/pose3d`; README, "The 3D view beside the clip").
    /// Down the line, forward bend follows the 2D measurement (31 degrees at address, r = 0.84)
    /// and pelvis turn at the top lands where motion capture puts professionals (middle 45,
    /// four in five between 30 and 58). The rest does not: the model turns chest and hips as
    /// one block (chest turn 48 where motion capture finds 90 to 105, two degrees more than the
    /// pelvis), reads the hips square at impact (-1 where they are about 40 open) and side
    /// bend at impact as 3 (about 30). Face-on, on those small pictures, forward bend changes
    /// sign and turn at impact runs from -66 to 66, so nothing is shown.
    ///
    /// The second body model (`BodyModel3D`, MediaPipe's) was read on the same swings
    /// (`Tools/bodymodel`): down the line its middle professional has the chest turned 103 at
    /// the top and the pelvis 44, where motion capture has them, so chest turn at the top is
    /// shown too, as "about" and never judged: one swing's reading is not proven. At impact
    /// and face-on it does no better than the phone's own.
    static func shown(faceOn: Bool, model: String? = nil) -> [BodyNumber] {
        if faceOn { return [] }
        return model == Pose3DTrack.secondModel ? [.forwardBend, .pelvisTurnAtTop, .chestTurn] : [.forwardBend, .pelvisTurnAtTop]
    }

    /// +1 or -1 so that turning away from the target comes out positive whichever way the golfer faces.
    static func turnSign(_ track: Pose3DTrack, topIndex: Int?) -> Double {
        let chest = track.turns("leftShoulder", "rightShoulder")
        if let k = topIndex, k < chest.count, let value = chest[k], value < 0 { return -1 }
        return 1
    }

    static func angles(_ track: Pose3DTrack, at i: Int, sign: Double) -> BodyAngles {
        var out = BodyAngles()
        guard i >= 0, i < track.frames.count else { return out }
        out.pelvisTurn = track.turns("leftHip", "rightHip")[i].map { $0 * sign }
        out.chestTurn = track.turns("leftShoulder", "rightShoulder")[i].map { $0 * sign }
        if let p = out.pelvisTurn, let c = out.chestTurn { out.xFactor = c - p }

        // Fixed sideways and forward directions, taken from the hip line at address.
        guard let first = track.frames.first,
              let l0 = first.joints["leftHip"], let r0 = first.joints["rightHip"],
              let root0 = first.joints["root"], let chest0 = first.joints["centerShoulder"],
              let root = track.frames[i].joints["root"], let chest = track.frames[i].joints["centerShoulder"],
              l0.count == 3, r0.count == 3, root0.count == 3, chest0.count == 3, root.count == 3, chest.count == 3
        else { return out }
        var ux = Double(r0[0] - l0[0]), uz = Double(r0[2] - l0[2])
        let length = max(1e-9, (ux * ux + uz * uz).squareRoot())
        ux /= length
        uz /= length
        var fx = -uz, fz = ux
        // "Forward" is whichever way the spine leans at address.
        let lean0 = Double(chest0[0] - root0[0]) * fx + Double(chest0[2] - root0[2]) * fz
        if lean0 < 0 { fx = -fx; fz = -fz }

        let sx = Double(chest[0] - root[0]), sy = Double(chest[1] - root[1]), sz = Double(chest[2] - root[2])
        out.chestBend = atan2(sx * fx + sz * fz, sy) * 180 / .pi
        out.sideBend = atan2(sx * ux + sz * uz, sy) * 180 / .pi
        return out
    }

    /// Hip and chest turn at the top, taken from the whole backswing instead of one picture.
    struct TopTurn: Equatable {
        var pelvis: Double?
        var chest: Double?
        /// Why neither turn is worth showing, when the reading cannot be right.
        var doubt: Doubt?

        enum Doubt: Equatable {
            /// The chest read as turning hardly further than the hips: the body models' known
            /// mistake (both turning as one block).
            case oneBlock
            /// A turn further than a body goes: the model lost the golfer part-way.
            case beyondABody
        }
    }

    /// Below this many degrees between chest and pelvis at the top, the reading is taken for
    /// the one-block mistake. Motion capture has tour players 35 to 55 apart; on the 585
    /// down-the-line reference swings, 32 of the 34 readings under 25 came with a chest turn
    /// of 62 or less, far short of any professional (`Tools/bodymodel`, the "app" jobs).
    static let oneBlockBelow = 25.0
    /// Past these no golfer turns (motion capture has tour players' chests at 90 to 105 and
    /// pelvises at 45 to 55): 23 more of those readings, some of several hundred degrees.
    static let chestBeyond = 140.0
    static let pelvisBeyond = 80.0

    /// The turn at the top for the second body model: the most each line turns between
    /// address and half-way down, after each reading is replaced by the middle one of the five
    /// around it. One picture at the 2D tracking's "top" moment is at the mercy of that one
    /// reading and of the moment being a little out. Chosen on 150 reference swings and
    /// tried on 435 others: a swing lands nearer its own player's other swings (typically 7
    /// degrees from their middle against 9, nine in ten within 29 against 36), far fewer
    /// read under 60 (37 against 62), and the middle professional reads 5 higher (107). On
    /// sharp phone clips it gave what the single picture gave, to within 3 degrees.
    static func topTurn(_ track: Pose3DTrack, topTime: Double, impactTime: Double?, sign: Double) -> TopTurn {
        let until = topTime + 0.5 * max(0, (impactTime ?? topTime) - topTime)
        func most(_ a: String, _ b: String) -> Double? {
            let turns = track.turns(a, b)
            var run: [Double] = []
            for k in track.frames.indices where track.frames[k].t <= until {
                if let turn = turns[k] { run.append(turn * sign) }
            }
            guard run.count >= 3 else { return nil }
            var best = -Double.infinity
            for k in run.indices {
                let near = run[max(0, k - 2)...min(run.count - 1, k + 2)].sorted()
                let middle = near.count % 2 == 1 ? near[near.count / 2] : (near[near.count / 2 - 1] + near[near.count / 2]) / 2
                best = max(best, middle)
            }
            return best
        }
        let pelvis = most("leftHip", "rightHip"), chest = most("leftShoulder", "rightShoulder")
        var doubt: TopTurn.Doubt?
        if let pelvis, let chest {
            if chest > chestBeyond || pelvis > pelvisBeyond {
                doubt = .beyondABody
            } else if chest - pelvis < oneBlockBelow {
                doubt = .oneBlock
            }
        }
        return TopTurn(pelvis: pelvis, chest: chest, doubt: doubt)
    }

    /// The angles at any moment, for numbers that change as a clip is dragged through: slid
    /// evenly between the pictures either side, like the figure itself.
    static func angles(_ track: Pose3DTrack, time: Double, sign: Double) -> BodyAngles {
        guard let place = track.span(at: time) else { return BodyAngles() }
        let a = angles(track, at: place.from, sign: sign)
        guard place.share > 0 else { return a }
        let b = angles(track, at: place.to, sign: sign)
        func slide(_ x: Double?, _ y: Double?) -> Double? {
            if let x, let y { return x + (y - x) * place.share }
            return x ?? y
        }
        return BodyAngles(pelvisTurn: slide(a.pelvisTurn, b.pelvisTurn), chestTurn: slide(a.chestTurn, b.chestTurn),
                          xFactor: slide(a.xFactor, b.xFactor), chestBend: slide(a.chestBend, b.chestBend),
                          sideBend: slide(a.sideBend, b.sideBend))
    }

    static func sequence(_ track: Pose3DTrack, topTime: Double, impactTime: Double) -> KinematicSequence? {
        guard impactTime > topTime else { return nil }
        let pelvisTurns = track.turns("leftHip", "rightHip")
        let chestTurns = track.turns("leftShoulder", "rightShoulder")
        let topIndex = track.index(nearest: topTime)
        let sign = turnSign(track, topIndex: topIndex)

        // Keep only frames where everything needed was seen.
        struct Row { var t: Double; var pelvis: Double; var chest: Double; var hand: [Double] }
        var rows: [Row] = []
        for (i, frame) in track.frames.enumerated() {
            guard let p = pelvisTurns[i], let c = chestTurns[i] else { continue }
            let wrists = [frame.joints["leftWrist"], frame.joints["rightWrist"]].compactMap { $0 }.filter { $0.count == 3 }
            guard !wrists.isEmpty else { continue }
            let n = Double(wrists.count)
            let hand = (0..<3).map { axis in wrists.reduce(0.0) { $0 + Double($1[axis]) } / n }
            rows.append(Row(t: frame.t, pelvis: p, chest: c, hand: hand))
        }
        guard rows.count >= 7 else { return nil }

        // Speeds by central difference. Downswing rotation runs opposite to the backswing, hence the minus.
        var times: [Double] = [], pelvis: [Double] = [], chest: [Double] = [], hands: [Double] = []
        for j in 1..<(rows.count - 1) {
            let dt = rows[j + 1].t - rows[j - 1].t
            guard dt > 0 else { continue }
            times.append(rows[j].t)
            pelvis.append(-sign * (rows[j + 1].pelvis - rows[j - 1].pelvis) / dt)
            chest.append(-sign * (rows[j + 1].chest - rows[j - 1].chest) / dt)
            let d = (0..<3).map { rows[j + 1].hand[$0] - rows[j - 1].hand[$0] }
            hands.append((d[0] * d[0] + d[1] * d[1] + d[2] * d[2]).squareRoot() / dt)
        }

        let span = impactTime - topTime
        let window = times.indices.filter { times[$0] >= topTime - 0.05 * span && times[$0] <= impactTime + 0.15 * span }
        guard window.count >= 5 else { return nil }

        /// Peak value and its time, refined between samples with a parabola.
        func peak(_ v: [Double]) -> (time: Double, value: Double)? {
            guard let k = window.max(by: { v[$0] < v[$1] }), v[k] > 0 else { return nil }
            var time = times[k]
            if k > 0, k < v.count - 1 {
                let a = v[k - 1], b = v[k], c = v[k + 1]
                let denominator = a - 2 * b + c
                if abs(denominator) > 1e-12 {
                    let offset = max(-0.5, min(0.5, 0.5 * (a - c) / denominator))
                    time += offset * (offset >= 0 ? times[k + 1] - times[k] : times[k] - times[k - 1])
                }
            }
            return (time, v[k])
        }
        guard let pp = peak(pelvis), let cp = peak(chest), let hp = peak(hands) else { return nil }

        let samples = window.enumerated().map { n, k in
            KinematicSequence.Sample(id: n, t: times[k],
                                     pelvis: max(0, pelvis[k]) / pp.value * 100,
                                     chest: max(0, chest[k]) / cp.value * 100,
                                     hands: hands[k] / hp.value * 100)
        }
        return KinematicSequence(pelvisPeakTime: pp.time, chestPeakTime: cp.time, handsPeakTime: hp.time,
                                 pelvisPeak: pp.value, chestPeak: cp.value, handsPeak: hp.value, samples: samples)
    }
}
