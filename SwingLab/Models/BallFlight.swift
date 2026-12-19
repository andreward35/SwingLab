import Foundation

/// What the camera was when the clip was filmed: how wide it sees and how the phone was held.
/// Range mode knows these; for an imported clip they are assumed, and the ball's numbers are
/// rougher for it.
struct BallCamera: Codable, Sendable, Equatable {
    /// The angle the lens sees along the picture's long side, in degrees.
    var longSideFieldOfView: Double
    /// How far the phone leans, as `SetupGuide.lean` gives it: `back` is positive when the
    /// screen tips toward the sky (the camera then looks down), `side` when the top leans
    /// to the right.
    var leanBack: Double = 0
    var leanSide: Double = 0
    /// False when the numbers are a typical phone's and an upright stand, not this clip's.
    var measured: Bool = false

    /// A typical iPhone main camera filming video, stood upright.
    static let assumed = BallCamera(longSideFieldOfView: 63)

    /// The lens's focal length counted in pixels of the picture.
    func focal(width: Double, height: Double) -> Double {
        let fov = min(max(longSideFieldOfView, 20), 120) * .pi / 180
        return max(width, height) / 2 / tan(fov / 2)
    }

    /// Which way is up, as the camera sees it (x to the picture's right, y up the picture,
    /// z the way the camera looks). A phone leaning more than a set-up would allow is taken
    /// as upright: its lean was not measured in the way this needs.
    var up: BallFlight.V3 {
        guard abs(leanSide) < 20, abs(leanBack) < 45 else { return BallFlight.V3(0, 1, 0) }
        let b = leanBack * .pi / 180, s = leanSide * .pi / 180
        return BallFlight.V3(-cos(b) * sin(s), cos(b) * cos(s), -sin(b))
    }
}

/// How a phone reads one picture: strip by strip across its short side, taking `seconds`
/// from first strip to last. A ball that crosses the strips between two pictures is caught
/// a little early or late, and its speed reads wrong by that much. Unknown for every phone
/// so far, so the app passes none and marks a speed that depends on it as rough.
struct BallScan: Sendable, Equatable {
    var seconds: Double
    /// True when the strips are read from the picture's left to its right (a portrait clip);
    /// false for top to bottom.
    var acrossX: Bool
    var reversed: Bool = false
}

/// The ball at rest before it was hit: where in the picture (pixels, from the top left) and
/// how wide it looks.
struct BallRest: Sendable, Equatable {
    var x: Double
    var y: Double
    var diameter: Double
}

/// One place the ball was seen after it was hit.
struct BallSighting: Sendable, Equatable {
    var t: Double
    var x: Double
    var y: Double
    /// How much brighter than the background, summed over the blob: the bigger, the surer.
    var strength: Double = 1
}

/// The ball's launch as one phone can estimate it. Every number is an estimate: nothing
/// here has been compared with a launch monitor.
struct BallLaunch: Codable, Sendable, Equatable {
    /// Metres a second.
    var speed: Double?
    /// True when the speed leans on something unknown: how long the phone takes to read one
    /// picture, which matters when the ball flies across the strips it is read in.
    var speedIsRough: Bool = false
    /// Degrees up from level.
    var launchAngle: Double?
    /// Down the line only: degrees to the side of where the camera points. Positive is the
    /// far side from the golfer, negative the golfer's own side, so it reads the same for
    /// either hand.
    var startDirection: Double?
    /// Down the line only: how far the ball had moved sideways from its starting line when
    /// last seen, in degrees as the camera sees it. Positive is away from the golfer.
    var curve: Double?
    /// How long after the strike the ball was followed, in seconds.
    var followedFor: Double = 0
    /// How many pictures the launch was worked out from.
    var sightings: Int = 0
    /// Camera to ball, in metres, from how big the ball looks.
    var distance: Double = 0
    /// When the ball left, in the clip's time.
    var impactTime: Double = 0
    /// How far the sightings sit from the fitted flight, in pixels (the smaller the better).
    var misfit: Double = 0
    /// False when the lens and the phone's lean were assumed.
    var cameraMeasured: Bool = false
    var faceOn: Bool = false

    var speedMPH: Double? { speed.map { $0 * 2.23694 } }
}

/// What is kept of the ball with a swing: its path in the picture (shares of the picture,
/// from the top left) and, when it could be measured, its launch. A path saved before the
/// app measured the ball reads as one without a launch.
struct BallMeasured: Codable, Sendable {
    var points: [BallPoint]
    var launch: BallLaunch? = nil
}

/// Works the ball's launch out of where it was seen in the picture.
///
/// A ball flying off in a straight line is seen along a ray that is the ray to its resting
/// place plus its velocity times the time gone by, the velocity counted in "distances to the
/// ball per second". So the pictures alone give the direction of flight exactly, and the
/// speed as a share of how far away the ball is; how big the ball looks gives that distance.
/// Down the line the ball shrinks toward one point of the picture (where its line of flight
/// meets the horizon), and how quickly it closes on that point is its speed. Face-on it
/// crosses the picture, and the sums hold it to the plane it is filmed against.
enum BallFlight {

    struct V3: Sendable, Equatable {
        var x: Double, y: Double, z: Double
        init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
        static func + (a: V3, b: V3) -> V3 { V3(a.x + b.x, a.y + b.y, a.z + b.z) }
        static func - (a: V3, b: V3) -> V3 { V3(a.x - b.x, a.y - b.y, a.z - b.z) }
        static func * (a: V3, k: Double) -> V3 { V3(a.x * k, a.y * k, a.z * k) }
        func dot(_ b: V3) -> Double { x * b.x + y * b.y + z * b.z }
        func cross(_ b: V3) -> V3 { V3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
        var length: Double { dot(self).squareRoot() }
        var unit: V3 { let l = length; return l > 0 ? self * (1 / l) : self }
    }

    /// A golf ball's width in metres.
    static let ballDiameter = 0.04267
    static let gravity = 9.81
    /// How quickly the air slows a golf ball: metres a second lost, per second, for each
    /// (metre a second) squared. A middling figure; spin and dimples move it.
    static let drag = 0.0047
    /// How hard backspin lifts a ball, counted the same way. It works against gravity, and
    /// in the first moments is the larger of the two. A middling figure again: a wedge's
    /// spin lifts more and a driver's less, which is why the launch angle is "about".
    static let lift = 0.0037
    /// The launch is worked out from the ball's first moments only: later the air, the spin
    /// and gravity have bent the flight more than the sums allow for.
    static let launchWindow = 0.10
    /// Limits on what is believed. Outside them the app says nothing.
    /// The fastest tour drives leave at about 85 m/s (190 mph).
    static let speedRange: ClosedRange<Double> = 4...88
    static let launchRange: ClosedRange<Double> = -3...60
    static let startLimit = 35.0
    /// A fit this many pixels out, counted against a picture 1920 tall, is not a ball.
    static let misfitLimit = 3.5

    /// The level directions as the camera sees them: across, up and forward.
    struct Level {
        var across: V3, up: V3, forward: V3
        init(camera: BallCamera) {
            up = camera.up.unit
            let ahead = V3(0, 0, 1)
            forward = (ahead - up * ahead.dot(up)).unit
            across = up.cross(forward).unit
        }
        func toLevel(_ v: V3) -> V3 { V3(v.dot(across), v.dot(up), v.dot(forward)) }
        func toCamera(_ v: V3) -> V3 { across * v.x + up * v.y + forward * v.z }
    }

    /// The picture's geometry.
    struct Picture: Sendable, Equatable {
        var width: Double
        var height: Double
        var focal: Double
        init(width: Double, height: Double, camera: BallCamera) {
            self.width = width
            self.height = height
            focal = camera.focal(width: width, height: height)
        }
        /// The ray through a pixel, with z = 1.
        func ray(x: Double, y: Double) -> V3 {
            V3((x - width / 2) / focal, (height / 2 - y) / focal, 1)
        }
        /// Where a direction lands in the picture; nil behind the camera.
        func pixel(_ v: V3) -> (x: Double, y: Double)? {
            guard v.z > 1e-6 else { return nil }
            return (width / 2 + focal * v.x / v.z, height / 2 - focal * v.y / v.z)
        }
    }

    /// How far away the ball is, in metres along the camera's view (z), from its width in
    /// the picture. Off to the side of the picture a ball looks a little bigger.
    static func depth(of rest: BallRest, picture: Picture) -> Double {
        let ray = picture.ray(x: rest.x, y: rest.y)
        let cosine = 1 / ray.length
        let range = picture.focal * ballDiameter / (max(rest.diameter, 0.5) * pow(cosine, 1.5))
        return range * cosine
    }

    /// A fitted flight: velocity in distances-to-the-ball per second (camera's directions),
    /// the moment it left, and how far the sightings sit from it.
    struct Fit: Sendable, Equatable {
        var velocity: V3
        var impact: Double
        var misfit: Double
        var used: Int
    }

    /// The moment a sighting was really caught, allowing for the strip-by-strip scan.
    static func caught(_ s: BallSighting, picture: Picture, scan: BallScan?) -> Double {
        guard let scan else { return s.t }
        var share = scan.acrossX ? s.x / picture.width : s.y / picture.height
        if scan.reversed { share = 1 - share }
        return s.t + scan.seconds * min(max(share, 0), 1)
    }

    /// Where the fitted flight has the ball at `after` seconds from the strike, as a ray.
    /// `depth` (metres to the resting ball) lets gravity and the air's drag be allowed for.
    static func ray(rest: V3, velocity: V3, after: Double, depth: Double?, level: Level?) -> V3 {
        guard after > 0 else { return rest }
        let bent = bend(velocity: velocity, after: after, depth: depth, level: level)
        return rest + velocity * bent.travel + bent.rise
    }

    /// What the air and gravity do to a straight flight in `after` seconds: the ball has
    /// covered `travel` seconds' worth of its first speed, and has risen (or fallen) by
    /// `rise`, counted in distances to the ball.
    static func bend(velocity: V3, after: Double, depth: Double?, level: Level?) -> (travel: Double, rise: V3) {
        guard let depth, depth > 0, let level else { return (after, V3(0, 0, 0)) }
        let speed = velocity.length * depth
        // The air: the ball covers ln(1 + c v t) / c metres, not v t.
        let k = drag * speed * after
        let travel = k > 1e-9 ? after * log(1 + k) / k : after
        let upward = lift * speed * speed - gravity
        return (travel, level.up * (0.5 * upward * after * after / depth))
    }

    /// Fits a flight to sightings, for one guess at the moment of the strike.
    private static func fit(at impact: Double, rest: V3, times: [Double], rays: [V3], weights: [Double],
                            picture: Picture, depth: Double?, level: Level?, held: V3?) -> Fit? {
        var velocity = V3(0, 0, 0)
        var have = false
        // Twice round: the second time with the air and gravity taken from the first answer.
        for pass in 0..<3 {
            // Unknowns: the velocity, or with `held` its two parts in the plane across `held`.
            var basis: [V3] = [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)]
            if let held {
                let n = held.unit
                let a = (abs(n.x) < 0.9 ? V3(1, 0, 0) : V3(0, 1, 0))
                let e1 = (a - n * a.dot(n)).unit
                basis = [e1, n.cross(e1).unit]
            }
            let n = basis.count
            var ata = [Double](repeating: 0, count: n * n)
            var atb = [Double](repeating: 0, count: n)
            var count = 0
            for i in times.indices {
                let tau = times[i] - impact
                guard tau > 0 else { continue }
                var travel = tau
                var known = rest
                if have {
                    let bent = bend(velocity: velocity, after: tau, depth: depth, level: level)
                    travel = bent.travel
                    known = known + bent.rise
                }
                // The sighting's ray (a, b, 1) must be along known + v * travel:
                //   (known.x + v.x T) - a (known.z + v.z T) = 0, and the same for y.
                let a = rays[i].x, b = rays[i].y
                // Weight so the misfit is counted in the picture, not far out along the ray.
                let scale = have ? max(0.05, known.z + velocity.z * travel) : 1
                let w = weights[i] / scale
                var rowX = [Double](repeating: 0, count: n)
                var rowY = [Double](repeating: 0, count: n)
                for j in 0..<n {
                    rowX[j] = (basis[j].x - a * basis[j].z) * travel * w
                    rowY[j] = (basis[j].y - b * basis[j].z) * travel * w
                }
                let rhsX = (a * known.z - known.x) * w
                let rhsY = (b * known.z - known.y) * w
                for j in 0..<n {
                    for k in 0..<n { ata[j * n + k] += rowX[j] * rowX[k] + rowY[j] * rowY[k] }
                    atb[j] += rowX[j] * rhsX + rowY[j] * rhsY
                }
                count += 1
            }
            guard count >= 1, let solved = solve(ata, atb, n) else { return nil }
            var v = V3(0, 0, 0)
            for j in 0..<n { v = v + basis[j] * solved[j] }
            velocity = v
            have = true
            if depth == nil && pass == 1 { break }
        }
        // How far the sightings sit from that flight, in pixels.
        var sum = 0.0, total = 0.0
        var used = 0
        for i in times.indices {
            let tau = times[i] - impact
            guard tau > 0 else {
                // A sighting from before the ball left counts as wholly missed.
                sum += weights[i] * 400
                total += weights[i]
                continue
            }
            let model = ray(rest: rest, velocity: velocity, after: tau, depth: depth, level: level)
            guard let p = picture.pixel(model), let q = picture.pixel(rays[i]) else { return nil }
            let dx = p.x - q.x, dy = p.y - q.y
            sum += weights[i] * (dx * dx + dy * dy)
            total += weights[i]
            used += 1
        }
        guard total > 0 else { return nil }
        return Fit(velocity: velocity, impact: impact, misfit: (sum / total).squareRoot(), used: used)
    }

    /// Solves a small set of equations (symmetric, positive); nil when they do not pin the answer.
    static func solve(_ a: [Double], _ b: [Double], _ n: Int) -> [Double]? {
        var m = a, r = b
        for i in 0..<n {
            var pivot = i
            for j in i + 1..<max(n, i + 1) where abs(m[j * n + i]) > abs(m[pivot * n + i]) { pivot = j }
            guard abs(m[pivot * n + i]) > 1e-14 else { return nil }
            if pivot != i {
                for k in 0..<n { m.swapAt(i * n + k, pivot * n + k) }
                r.swapAt(i, pivot)
            }
            for j in i + 1..<max(n, i + 1) {
                let f = m[j * n + i] / m[i * n + i]
                guard f != 0 else { continue }
                for k in i..<n { m[j * n + k] -= f * m[i * n + k] }
                r[j] -= f * r[i]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            var s = r[i]
            for k in i + 1..<max(n, i + 1) { s -= m[i * n + k] * x[k] }
            x[i] = s / m[i * n + i]
        }
        return x
    }

    /// Fits a flight to the sightings. The moment of the strike is looked for between
    /// `earliest` and `latest`. Face-on the ball is held to the plane it is filmed against
    /// (`faceOn`): three or four pictures cannot say how fast it comes toward the camera.
    static func fit(rest: BallRest, sightings: [BallSighting], picture: Picture, camera: BallCamera,
                    faceOn: Bool, earliest: Double, latest: Double, scan: BallScan? = nil,
                    useDepth: Bool = true) -> Fit? {
        guard !sightings.isEmpty, latest >= earliest else { return nil }
        let level = Level(camera: camera)
        let restRay = picture.ray(x: rest.x, y: rest.y)
        let depth: Double? = useDepth ? Self.depth(of: rest, picture: picture) : nil
        let times: [Double] = sightings.map { caught($0, picture: picture, scan: scan) }
        let rays: [V3] = sightings.map { picture.ray(x: $0.x, y: $0.y) }
        let weights = [Double](repeating: 1, count: sightings.count)
        let held: V3? = faceOn ? level.forward : nil
        func at(_ t: Double) -> Fit? {
            fit(at: t, rest: restRay, times: times, rays: rays, weights: weights, picture: picture,
                depth: depth, level: level, held: held)
        }
        // A coarse look, then closer round the best.
        var best: Fit?
        let steps = 24
        for i in 0...steps {
            let t = earliest + (latest - earliest) * Double(i) / Double(steps)
            if let f = at(t), f.misfit < (best?.misfit ?? .infinity) { best = f }
        }
        guard var found = best else { return nil }
        var span = (latest - earliest) / Double(steps)
        for _ in 0..<18 where span > 1e-7 {
            span /= 2
            for t in [found.impact - span, found.impact + span] where t >= earliest - 1e-9 && t <= latest + 1e-9 {
                if let f = at(t), f.misfit < found.misfit { found = f }
            }
        }
        return found
    }

    /// Turns a fitted flight into the launch numbers, or nil when they are not believable.
    /// `golferSide` is -1 when the golfer stands to the picture's left of the ball, +1 to
    /// its right (down the line): it makes "away from the golfer" positive for either hand.
    static func launch(from fit: Fit, rest: BallRest, picture: Picture, camera: BallCamera, faceOn: Bool,
                       golferSide: Double) -> BallLaunch? {
        let level = Level(camera: camera)
        let depth = Self.depth(of: rest, picture: picture)
        let v = level.toLevel(fit.velocity) * depth          // metres a second: across, up, forward
        let speed = v.length
        let along = (v.x * v.x + v.z * v.z).squareRoot()
        guard speed > 0, along > 0 else { return nil }
        let angle = atan2(v.y, along) * 180 / .pi
        var out = BallLaunch()
        out.faceOn = faceOn
        out.cameraMeasured = camera.measured
        out.distance = depth
        out.impactTime = fit.impact
        out.misfit = fit.misfit
        out.sightings = fit.used
        out.speed = speed
        out.launchAngle = angle
        // The phone reads a picture in strips that run along its long side, one after
        // another across the short side. A ball that crosses the strips is caught early or
        // late: face-on in an upright picture, down the line in one filmed on its side.
        let uprightPicture = picture.height >= picture.width
        out.speedIsRough = faceOn == uprightPicture
        if !faceOn {
            guard v.z > 0 else { return nil }       // a ball coming back at the camera is not one
            let side = atan2(v.x, v.z) * 180 / .pi  // positive to the picture's right
            out.startDirection = golferSide < 0 ? side : -side
        }
        let scale = max(picture.width, picture.height) / 1920
        guard speedRange.contains(speed), launchRange.contains(angle),
              abs(out.startDirection ?? 0) <= startLimit,
              fit.misfit <= misfitLimit * max(scale, 0.4) else { return nil }
        return out
    }

    /// How far to the side of its fitted line a sighting is, in degrees as the camera sees
    /// it, positive to the picture's right. Down the line this is the ball curving.
    static func sideways(of s: BallSighting, fit: Fit, rest: BallRest, picture: Picture, camera: BallCamera,
                         scan: BallScan? = nil) -> Double? {
        let level = Level(camera: camera)
        let depth = Self.depth(of: rest, picture: picture)
        let tau = caught(s, picture: picture, scan: scan) - fit.impact
        guard tau > 0 else { return nil }
        let model = level.toLevel(ray(rest: picture.ray(x: rest.x, y: rest.y), velocity: fit.velocity, after: tau,
                                      depth: depth, level: level))
        let seen = level.toLevel(picture.ray(x: s.x, y: s.y))
        guard model.z > 0, seen.z > 0 else { return nil }
        return (atan2(seen.x, seen.z) - atan2(model.x, model.z)) * 180 / .pi
    }

    // MARK: Words

    /// The lines the swing screen shows. Everything is "about": none of it has been checked
    /// against a launch monitor. No side is named: the golfer's own side and the far side.
    static func lines(_ launch: BallLaunch) -> [(title: String, value: String, note: String?)] {
        var out: [(title: String, value: String, note: String?)] = []
        if let mph = launch.speedMPH {
            let rounded = Int((mph / (launch.speedIsRough ? 5 : 1)).rounded()) * (launch.speedIsRough ? 5 : 1)
            out.append(("Ball speed", (launch.speedIsRough ? "roughly " : "about ") + "\(rounded) mph",
                        launch.speedIsRough
                            ? "Rough: a phone reads each picture strip by strip, and a ball crossing it this fast can read about a tenth fast or slow. Down the line does not have this problem."
                            : nil))
        }
        if let angle = launch.launchAngle {
            out.append(("Launch angle", "about \(Int(angle.rounded()))°", nil))
        }
        if let start = launch.startDirection {
            let size = abs(start)
            let value: String
            if size < 0.75 {
                value = "along the camera's line"
            } else {
                value = String(format: "about %.0f° to %@", size, start > 0 ? "the far side" : "your side")
            }
            out.append(("Start direction", value,
                        "Measured against where the camera points, so it is only as true as the phone's aim. The change from one shot to the next does not depend on the aim."))
        }
        if let curve = launch.curve, launch.followedFor >= 0.3 {
            let value = abs(curve) < 0.4 ? "none seen" : (curve > 0 ? "away from you" : "toward you")
            out.append(("Curve", value, String(format: "The ball was followed for %.1f s; it goes on curving after that.", launch.followedFor)))
        }
        return out
    }

    /// What goes under the numbers, always.
    static func caution(_ launch: BallLaunch) -> String {
        var text = "Estimates from the video, never checked against a launch monitor."
        if !launch.cameraMeasured {
            text += " This clip was not filmed in range mode, so the lens and the phone's lean are assumed and the numbers are rougher."
        }
        return text
    }
}
