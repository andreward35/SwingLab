import Foundation

/// The sums around the second 3D body model (MediaPipe's pose model, kept in the app as
/// `PoseLandmarks`): where in the picture to show it the golfer, and how to read its answer.
///
/// The model looks at a square of 256 x 256 pixels with one person in it, standing upright in
/// the square, and gives 39 points twice over: where each is in the square, and where each is
/// in metres from the middle of the hips. Checked on 300 professional swings
/// (`Tools/bodymodel`; Docs/swing-knowledge.md, "A second 3D body model"), it reads a swing
/// well only when the swing looks right-handed, so a left-hander is shown to it flipped side
/// to side and its answer is flipped back here.
enum BodyModelMaths {

    static let side = 256.0             // the square the model looks at, in pixels
    static let points = 39              // 33 of the body, and 6 the model uses for itself

    /// A square in the picture, in pixels from its top-left corner: its middle, its side, and
    /// how far it is turned clockwise (radians) so that the golfer stands upright in it.
    struct Square: Equatable {
        var cx: Double
        var cy: Double
        var size: Double
        var angle: Double

        /// The point of the picture that lands on (u, v) of the square, both from the top-left.
        func pictured(u: Double, v: Double) -> (x: Double, y: Double) {
            let du = (u / BodyModelMaths.side - 0.5) * size, dv = (v / BodyModelMaths.side - 0.5) * size
            return (cx + du * cos(angle) - dv * sin(angle), cy + du * sin(angle) + dv * cos(angle))
        }
    }

    /// The model's own rule for its square: a middle (the hips), a point straight "up" the body
    /// on the circle that holds the whole person, and a quarter as much again for margin.
    static func square(middle: (x: Double, y: Double), rim: (x: Double, y: Double)) -> Square? {
        let dx = rim.x - middle.x, dy = rim.y - middle.y
        let reach = (dx * dx + dy * dy).squareRoot()
        guard reach > 1, reach.isFinite else { return nil }
        var angle = Double.pi / 2 - atan2(-dy, dx)
        while angle > Double.pi { angle -= 2 * Double.pi }
        while angle < -Double.pi { angle += 2 * Double.pi }
        return Square(cx: middle.x, cy: middle.y, size: 2 * reach * 1.25, angle: angle)
    }

    /// The square for a first look, from the 2D tracking: around the hips, big enough for the
    /// farthest joint and a little more (hands and feet reach past their joints), leaning as
    /// the spine leans.
    static func square(around joints: [String: JointPoint], width: Double, height: Double) -> Square? {
        func place(_ name: String) -> (x: Double, y: Double)? {
            guard let p = joints[name], p.c > 0.1 else { return nil }
            return (p.x * width, p.y * height)
        }
        guard let lh = place("leftHip"), let rh = place("rightHip"),
              let ls = place("leftShoulder"), let rs = place("rightShoulder") else { return nil }
        let hips = ((lh.x + rh.x) / 2, (lh.y + rh.y) / 2), chest = ((ls.x + rs.x) / 2, (ls.y + rs.y) / 2)
        var reach = 0.0
        for name in joints.keys {
            guard let p = place(name) else { continue }
            reach = max(reach, ((p.x - hips.0) * (p.x - hips.0) + (p.y - hips.1) * (p.y - hips.1)).squareRoot())
        }
        reach *= 1.15
        let ux = chest.0 - hips.0, uy = chest.1 - hips.1
        let spine = (ux * ux + uy * uy).squareRoot()
        guard spine > 1, reach > 1 else { return nil }
        return square(middle: hips, rim: (hips.0 + ux / spine * reach, hips.1 + uy / spine * reach))
    }

    /// What the model said about one square.
    struct Reading {
        /// Each point in the picture, pixels from the top-left.
        var pictured: [(x: Double, y: Double)]
        /// Each point in metres from the middle of the hips: x across the picture, y down, z
        /// away from the camera (the model's own directions).
        var world: [[Double]]
        /// The square the model would want next: it marks the hips and the rim itself.
        var next: Square?
    }

    /// Reads the model's two lists. `flipped`: the square was shown to the model flipped side
    /// to side, so its answer is flipped back and its lefts and rights changed over.
    static func read(landmarks: [Float], world: [Float], in square: Square, flipped: Bool) -> Reading? {
        guard landmarks.count == points * 5, world.count == points * 3 else { return nil }
        let c = cos(square.angle), s = sin(square.angle)
        var pictured: [(x: Double, y: Double)] = []
        var metres: [[Double]] = []
        for k in 0..<points {
            var u = Double(landmarks[k * 5]), wx = Double(world[k * 3])
            let v = Double(landmarks[k * 5 + 1]), wy = Double(world[k * 3 + 1]), wz = Double(world[k * 3 + 2])
            if flipped {
                u = side - u
                wx = -wx
            }
            pictured.append(square.pictured(u: u, v: v))
            // The model's metres are measured along the square, which leans with the golfer.
            metres.append([wx * c - wy * s, wx * s + wy * c, wz])
        }
        guard pictured.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        if flipped {
            for (a, b) in mirrorPairs {
                pictured.swapAt(a, b)
                metres.swapAt(a, b)
            }
        }
        return Reading(pictured: pictured, world: metres, next: self.square(middle: pictured[33], rim: pictured[34]))
    }

    /// How far apart two readings of the same square put the body's 33 points, at worst, in
    /// pixels of the model's 256-pixel square. Used to compare one chip's sums with another's.
    static func apart(_ a: Reading, _ b: Reading, squareSize: Double) -> Double {
        guard a.pictured.count >= 33, b.pictured.count >= 33, squareSize > 0 else { return .infinity }
        var worst = 0.0
        for k in 0..<33 {
            let dx = a.pictured[k].x - b.pictured[k].x, dy = a.pictured[k].y - b.pictured[k].y
            worst = max(worst, (dx * dx + dy * dy).squareRoot())
        }
        return worst * side / squareSize
    }

    /// The model's points that come in a left and a right.
    static let mirrorPairs: [(Int, Int)] = [(1, 4), (2, 5), (3, 6), (7, 8), (9, 10), (11, 12), (13, 14), (15, 16),
                                            (17, 18), (19, 20), (21, 22), (23, 24), (25, 26), (27, 28), (29, 30), (31, 32)]

    /// The figure's joints from the model's points, in the app's own directions: metres from
    /// the middle of the hips, x across the picture, y up, z toward the camera.
    static func joints(_ world: [[Double]]) -> [String: [Float]] {
        guard world.count >= 33 else { return [:] }
        let hips = mid(world[23], world[24])
        func own(_ p: [Double]) -> [Float] { [Float(p[0] - hips[0]), Float(-(p[1] - hips[1])), Float(-(p[2] - hips[2]))] }
        let chest = mid(world[11], world[12]), head = mid(world[7], world[8])
        // The top of the head is not one of the model's points: it is taken to lie past the
        // ears, on the line up from the shoulders.
        let crown = (0..<3).map { head[$0] + (head[$0] - chest[$0]) * 0.55 }
        return [
            "root": [0, 0, 0], "spine": own(mid(hips, chest)), "centerShoulder": own(chest),
            "centerHead": own(head), "topHead": own(crown),
            "leftShoulder": own(world[11]), "rightShoulder": own(world[12]),
            "leftElbow": own(world[13]), "rightElbow": own(world[14]),
            "leftWrist": own(world[15]), "rightWrist": own(world[16]),
            "leftHip": own(world[23]), "rightHip": own(world[24]),
            "leftKnee": own(world[25]), "rightKnee": own(world[26]),
            "leftAnkle": own(world[27]), "rightAnkle": own(world[28]),
            // Feet and hands, so the figure stands on something and holds something: the
            // hand is taken as the middle of the first and last knuckles.
            "leftHeel": own(world[29]), "rightHeel": own(world[30]),
            "leftToe": own(world[31]), "rightToe": own(world[32]),
            "leftHand": own(mid(world[17], world[19])), "rightHand": own(mid(world[18], world[20]))
        ]
    }

    private static func mid(_ a: [Double], _ b: [Double]) -> [Double] {
        (0..<3).map { (a[$0] + b[$0]) / 2 }
    }

    /// Takes the shake out of a run of pictures: each joint is moved a little toward the
    /// average of its neighbours in time (a quarter from each side). The first and last
    /// pictures are left as they are, and so is any joint a neighbour does not have.
    static func steadied(_ frames: [Pose3DFrame]) -> [Pose3DFrame] {
        guard frames.count >= 3 else { return frames }
        var out = frames
        for i in 1..<(frames.count - 1) {
            for (name, now) in frames[i].joints {
                guard now.count == 3, let before = frames[i - 1].joints[name], let after = frames[i + 1].joints[name],
                      before.count == 3, after.count == 3 else { continue }
                // Unevenly spaced pictures: lean toward where the joint would be at this time
                // on the straight line between its neighbours.
                let span = frames[i + 1].t - frames[i - 1].t
                let share = span > 0 ? Float((frames[i].t - frames[i - 1].t) / span) : 0.5
                out[i].joints[name] = (0..<3).map { axis in
                    let between = before[axis] + (after[axis] - before[axis]) * share
                    return now[axis] * 0.5 + between * 0.5
                }
            }
        }
        return out
    }
}
