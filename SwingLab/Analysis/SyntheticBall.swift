import Foundation

/// A made-up shot seen by a made-up camera, for the tests: a ball of known speed and
/// direction flies as a real one does (air, gravity, spin) and is drawn into pictures as a
/// phone would record it (a short smear for each exposure, grain, a club head going by).
/// Nothing here is a real shot. It shows that the sums are right, not that a phone's video
/// is good enough for them.
struct SyntheticBall {
    typealias V3 = BallFlight.V3

    var width = 1080
    var height = 1920
    var fps = 240.0
    var camera = BallCamera(longSideFieldOfView: 63, leanBack: 3, leanSide: 0, measured: true)
    var faceOn = false
    /// Where the ball rests, in metres from the camera: across (to the picture's right),
    /// up (it is below the camera) and forward.
    var ball = V3(0.45, -1.1, 4.2)
    /// Metres a second, degrees up from level.
    var speed = 62.0
    var launchAngle = 14.0
    /// Down the line: degrees to the picture's right of where the camera points. Face-on:
    /// +1 for a ball going to the picture's right, -1 to its left, with `startDirection`
    /// then the degrees it flies away from the camera.
    var startDirection = 2.0
    var towardRight = 1.0
    /// Spin: metres a second squared up (backspin) and to the picture's right (sidespin).
    var lift = 17.0
    var sideways = 0.0
    /// The clip's time at which the ball is struck.
    var impact = 0.30
    var exposure = 1.0 / 1000
    var scan: BallScan? = nil
    /// Grain, in brightness steps.
    var noise = 2.0
    /// A club head passing through the ball: 0 for none, else how bright (0 to 255).
    var clubHead = 0.0
    /// Which side of the ball the golfer stands, in the picture: -1 its left, +1 its right.
    var golferSide = -1.0
    var ballBrightness = 235.0
    /// Sunshine: only the upper part of the ball is lit and the rest is darker than the
    /// ground, as on the first real clips.
    var sunlit = false
    /// Things knocked about at impact that then lie still (a tee, a divot): how many bright
    /// specks appear near the ball and stay.
    var debris = 0
    var seed: UInt64 = 7

    // A driving range, which the first real clips were not.
    /// Balls lying still out on the grass in front, there before the shot and after it.
    var rangeBalls = 0
    /// Somebody else's shot: where their ball rests (metres from the camera), how it leaves
    /// (as `speed`, `launchAngle` and `startDirection` above) and when it is struck, in
    /// seconds after ours (negative: before).
    struct Neighbour {
        var ball: V3
        var speed = 60.0
        var launchAngle = 15.0
        var startDirection = 0.0
        var after = -0.25
    }
    var neighbour: Neighbour?
    /// A net this many metres in front of the ball: the ball stops there and drops.
    var net: Double?
    /// How bright the ground and what is above the horizon are (0 to 255). An overcast sky
    /// is nearly as bright as the ball.
    var groundBrightness = 88.0
    var skyBrightness = 150.0
    /// How bright the ball is once it is in the air. Against the sky a ball is seen from
    /// below, its shaded side, and can be darker than the sky behind it.
    var ballBrightnessInFlight: Double?

    private var path: [(t: Double, p: V3)] = []
    private var neighbourPath: [(t: Double, p: V3)] = []

    init() {}

    var picture: BallFlight.Picture {
        BallFlight.Picture(width: Double(width), height: Double(height), camera: camera)
    }
    var level: BallFlight.Level { BallFlight.Level(camera: camera) }

    /// The ball's first velocity, in the level directions.
    var velocity: V3 {
        let up = launchAngle * .pi / 180, side = startDirection * .pi / 180
        if faceOn {
            return V3(towardRight * cos(up) * cos(side), sin(up), cos(up) * sin(side)) * speed
        }
        return V3(cos(up) * sin(side), sin(up), cos(up) * cos(side)) * speed
    }

    private static let flightStep = 0.00025

    /// One ball's flight, a quarter of a thousandth of a second at a time.
    private func flown(from start: V3, velocity: V3, lift: Double, sideways: Double, net: Double?, seconds: Double) -> [(t: Double, p: V3)] {
        var p = start, v = velocity
        let dt = SyntheticBall.flightStep
        var out: [(t: Double, p: V3)] = [(0, p)]
        var t = 0.0
        var caught = false
        while t < seconds {
            if !caught, let net, V3(p.x - start.x, 0, p.z - start.z).length >= net {
                // The net takes the ball's speed; it drops from there.
                caught = true
                v = V3(0, 0, 0)
            }
            var a = V3(0, -BallFlight.gravity, 0)
            if !caught {
                let s = v.length
                let along = V3(v.x, 0, v.z).unit
                let across = faceOn ? V3(0, 0, 1) : V3(along.z, 0, -along.x)
                a = v * (-BallFlight.drag * s) + V3(0, lift - BallFlight.gravity, 0) + across * sideways
            }
            v = v + a * dt
            p = p + v * dt
            if p.y < start.y { p.y = start.y; v = V3(0, 0, 0) }
            t += dt
            out.append((t, p))
        }
        return out
    }

    /// Works the flight out (and a neighbour's, if there is one).
    mutating func fly(for seconds: Double = 1.2) {
        path = flown(from: ball, velocity: velocity, lift: lift, sideways: sideways, net: net, seconds: seconds)
        neighbourPath = []
        if let other = neighbour {
            let up = other.launchAngle * .pi / 180, side = other.startDirection * .pi / 180
            let v: V3 = faceOn ? V3(towardRight * cos(up) * cos(side), sin(up), cos(up) * sin(side)) * other.speed
                               : V3(cos(up) * sin(side), sin(up), cos(up) * cos(side)) * other.speed
            neighbourPath = flown(from: other.ball, velocity: v, lift: 17, sideways: 0, net: net, seconds: seconds + 1)
        }
    }

    private func position(on path: [(t: Double, p: V3)], after: Double, rest: V3) -> V3 {
        guard after > 0, path.count > 1 else { return rest }
        let dt = SyntheticBall.flightStep
        let i = min(path.count - 2, Int(after / dt))
        let f = min(1, max(0, after / dt - Double(i)))
        return path[i].p + (path[i + 1].p - path[i].p) * f
    }

    /// Where the ball is, in the level directions, `after` seconds from the strike.
    func position(after: Double) -> V3 {
        position(on: path, after: after, rest: ball)
    }

    /// Where the neighbour's ball is, `after` seconds from our own strike.
    func neighbourPosition(after: Double) -> V3? {
        guard let other = neighbour else { return nil }
        return position(on: neighbourPath, after: after - other.after, rest: other.ball)
    }

    /// Where the balls lying on the range are, in the level directions: scattered in front,
    /// from ten metres out to a hundred and fifty.
    var rangeBallSpots: [V3] {
        (0..<rangeBalls).map { n in
            let far = 10 + 140 * abs(grain(n, 17, 5)).truncatingRemainder(dividingBy: 1)
            let wide = 0.35 * far * grain(n, 29, 3) / 2
            return faceOn ? V3(ball.x + towardRight * far, ball.y, ball.z + wide) : V3(ball.x + wide, ball.y, ball.z + far)
        }
    }

    /// Where a point lands in the picture and how wide a ball there looks.
    func seen(_ levelPoint: V3) -> (x: Double, y: Double, diameter: Double)? {
        let c = level.toCamera(levelPoint)
        guard let px = picture.pixel(c) else { return nil }
        let cosine = c.z / c.length
        return (px.x, px.y, picture.focal * BallFlight.ballDiameter / (c.z * cosine.squareRoot()))
    }

    /// The resting ball as the picture has it: what the finder should come back with.
    var rest: BallRest {
        let s = seen(ball) ?? (0, 0, 1)
        return BallRest(x: s.x, y: s.y, diameter: s.diameter)
    }

    func grain(_ x: Int, _ y: Int, _ frame: Int) -> Double {
        var h = UInt64(truncatingIfNeeded: x) &* 0x9E3779B97F4A7C15 ^ UInt64(truncatingIfNeeded: y) &* 0xC2B2AE3D27D4EB4F
            ^ UInt64(truncatingIfNeeded: frame) &* 0x165667B19E3779F9 ^ seed
        h ^= h >> 33; h = h &* 0xFF51AFD7ED558CCD; h ^= h >> 33
        // Roughly bell-shaped: the sum of four even draws.
        var sum = 0.0
        for k in 0..<4 { sum += Double((h >> (UInt64(k) * 16)) & 0xFFFF) / 65535.0 }
        return (sum - 2) * 1.73
    }

    /// The ground and what is behind it: darker below the horizon, lighter above, with a
    /// pattern that does not move.
    private func ground(_ x: Int, _ y: Int, horizon: Double) -> Double {
        let below = Double(y) > horizon
        let base = below ? groundBrightness : skyBrightness
        return base + 10 * sin(Double(x) * 0.013) * cos(Double(y) * 0.009) + 3 * grain(x / 3, y / 3, -1)
    }

    /// The club head `after` seconds from the strike (before it, negative): it swings on a
    /// circle through the ball, the hub above and on the golfer's side.
    private func club(after: Double) -> V3 {
        let radius = 1.15
        let hub = ball + V3(golferSide * 0.55, 1.0, 0)
        let out = (ball - hub).unit
        let onward = faceOn ? V3(towardRight, 0, 0) : V3(0, 0, 1)
        let angle = after * 38 / radius
        return hub + (out * cos(angle) + onward * sin(angle)) * radius
    }

    /// What is behind the ball in `region`, worked out once for a whole clip.
    func backdrop(_ region: BallRegion) -> [Float] {
        let horizonPoint = picture.pixel(level.toCamera(V3(0, 0, 1)))
        let horizon = horizonPoint?.y ?? Double(height) / 2
        var out = [Float](repeating: 0, count: region.width * region.height)
        for y in 0..<region.height {
            for x in 0..<region.width {
                out[y * region.width + x] = Float(ground(x + region.x0, y + region.y0, horizon: horizon))
            }
        }
        // Balls lying on the range: part of what is behind, in every picture alike.
        for spot in rangeBallSpots {
            guard let s = seen(spot) else { continue }
            let r = max(0.6, s.diameter / 2)
            let x0 = Int(s.x - r - 1) - region.x0, x1 = Int(s.x + r + 1) - region.x0
            let y0 = Int(s.y - r - 1) - region.y0, y1 = Int(s.y + r + 1) - region.y0
            guard x1 >= 0, y1 >= 0, x0 < region.width, y0 < region.height else { continue }
            for y in max(0, y0)...min(region.height - 1, y1) {
                for x in max(0, x0)...min(region.width - 1, x1) {
                    let dx = Double(x + region.x0) + 0.5 - s.x, dy = Double(y + region.y0) + 0.5 - s.y
                    let edge = min(1, max(0, (r - (dx * dx + dy * dy).squareRoot()) / 1.5 + 0.5))
                    let i = y * region.width + x
                    out[i] += (Float(ballBrightness) - out[i]) * Float(edge)
                }
            }
        }
        return out
    }

    /// One picture of the clip, cut to `region`.
    func picture(frame: Int, region: BallRegion, backdrop given: [Float]? = nil) -> BallPicture {
        let t = Double(frame) / fps
        var pixels = [UInt8](repeating: 0, count: region.width * region.height)
        let behind: [Float] = given ?? backdrop(region)
        var cover = [Double](repeating: 0, count: pixels.count)
        var dark = [Double](repeating: 0, count: pixels.count)
        var shade = [Double](repeating: 0, count: pixels.count)
        var flying = [Double](repeating: 0, count: pixels.count)
        let samples = 8

        // A disc drawn into `into`, a share of full for each exposure sample. `part` picks
        // the sunlit side of it (+1), the shaded side (-1) or all of it (0).
        func draw(_ at: (x: Double, y: Double, diameter: Double), into: inout [Double], part: Double = 0) {
            let r = at.diameter / 2
            let x0 = Int(at.x - r - 2) - region.x0, x1 = Int(at.x + r + 2) - region.x0
            let y0 = Int(at.y - r - 2) - region.y0, y1 = Int(at.y + r + 2) - region.y0
            guard x1 >= 0, y1 >= 0, x0 < region.width, y0 < region.height else { return }
            for y in max(0, y0)...min(region.height - 1, y1) {
                for x in max(0, x0)...min(region.width - 1, x1) {
                    let dx = Double(x + region.x0) + 0.5 - at.x, dy = Double(y + region.y0) + 0.5 - at.y
                    var edge = (r - (dx * dx + dy * dy).squareRoot()) / 1.5 + 0.5
                    if part != 0 {
                        // The sun is up and to one side: the line between light and shade
                        // runs through the ball's middle.
                        let lit = -(dx * 0.6 + dy * 0.8) * part / 1.5 + 0.5
                        edge = min(edge, lit)
                    }
                    if edge > 0 { into[y * region.width + x] += min(1, edge) / Double(samples) }
                }
            }
        }

        for k in 0..<samples {
            var moment = t + exposure * (Double(k) + 0.5) / Double(samples) - impact
            // A phone reads the picture strip by strip: the ball is caught later the
            // further along the scan it is. Two rounds settle where that is.
            if let scan {
                for _ in 0..<2 {
                    guard let s = seen(position(after: moment + 0)) else { break }
                    var share = scan.acrossX ? s.x / Double(width) : s.y / Double(height)
                    if scan.reversed { share = 1 - share }
                    moment = t + exposure * (Double(k) + 0.5) / Double(samples) - impact + scan.seconds * min(max(share, 0), 1)
                }
            }
            if let s = seen(position(after: moment)) {
                if sunlit {
                    draw(s, into: &cover, part: 1)
                    draw(s, into: &dark, part: -1)
                } else if moment > 0, ballBrightnessInFlight != nil {
                    draw(s, into: &flying)
                } else {
                    draw(s, into: &cover)
                }
            }
            if let other = neighbourPosition(after: moment), let s = seen(other) {
                draw(s, into: &cover)
            }
            // What impact knocked about lies still afterwards, near where the ball was.
            if debris > 0, moment > 0 {
                let r = rest
                for n in 0..<debris {
                    let dx = 35 * grain(n, 3, 11) * r.diameter / 16, dy = -20 * abs(grain(n, 7, 13)) * r.diameter / 16 - 2.5 * r.diameter
                    draw((r.x + dx, r.y + dy, r.diameter * 0.6), into: &cover)
                }
            }
            if clubHead > 0, moment > -0.03, moment < 0.14, let c = seen(club(after: moment)) {
                draw((c.x, c.y, c.diameter * 2.2), into: &shade)
            }
        }
        // Grain: a quick run of numbers, different for every picture, bell-shaped enough.
        var state: UInt64 = seed &+ UInt64(truncatingIfNeeded: frame) &* 0x9E3779B97F4A7C15
            &+ UInt64(truncatingIfNeeded: region.x0 &* 31 &+ region.y0)
        for i in 0..<pixels.count {
            var v = Double(behind[i])
            if shade[i] > 0 { v += (clubHead - v) * min(1, shade[i]) }
            if dark[i] > 0 { v += (v * 0.7 - v) * min(1, dark[i]) }
            if cover[i] > 0 { v += (ballBrightness - v) * min(1, cover[i]) }
            if flying[i] > 0, let inFlight = ballBrightnessInFlight { v += (inFlight - v) * min(1, flying[i]) }
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let a = Double((state >> 20) & 0xFFF), b = Double((state >> 32) & 0xFFF)
            let c = Double((state >> 44) & 0xFFF), d = Double(state >> 52)
            v += noise * ((a + b + c + d) / 4095.0 - 2) * 1.73
            pixels[i] = UInt8(max(0, min(255, v.rounded())))
        }
        return BallPicture(t: t, x0: region.x0, y0: region.y0, width: region.width, height: region.height, pixels: pixels)
    }

    /// Runs the app's finder over the made-up clip, as the app does: the ground first, then
    /// the flight.
    func measured(seconds: Double = 0.75, impactGuess: Double? = nil, torso: Double? = nil,
                  scanKnown: Bool = false) -> (rest: BallRest?, launch: BallLaunch?, path: [BallSighting]) {
        let guess = impactGuess ?? impact
        let r = rest
        let torsoPixels = torso ?? r.diameter * 0.5 / BallFlight.ballDiameter
        // Down the line the golfer stands to one side of the ball; face-on behind it.
        let hipX = faceOn ? r.x : r.x + golferSide * torsoPixels * 1.2
        let groundRegion = BallFinder.restRegion(hipX: hipX, ankleY: r.y - 0.1 * torsoPixels, torso: torsoPixels,
                                                 width: width, height: height)
        var first = BallFinder.Rest(impact: guess)
        let from = max(0, Int((guess - 0.18) * fps)), until = Int((guess + seconds) * fps)
        let groundBehind = backdrop(groundRegion)
        for frame in from...Int((guess + 0.21) * fps) {
            let dt = Double(frame) / fps - guess
            guard BallFinder.Rest.beforeWindow.contains(dt) || BallFinder.Rest.afterWindow.contains(dt) else { continue }
            first.add(picture(frame: frame, region: groundRegion, backdrop: groundBehind))
        }
        // As the app does: the likeliest few things that left the ground, and the ball is
        // the first of them that something flies away from.
        let ankleY = faceOn ? r.y - 0.45 * torsoPixels : r.y - 0.1 * torsoPixels
        let candidates = first.candidates(widths: BallFinder.ballWidths(torso: torsoPixels)) { x, y in
            !BallFinder.ownBall(x: x, y: y, hipX: hipX, ankleY: ankleY, torso: torsoPixels, faceOn: faceOn, facing: -golferSide)
        }
        for found in candidates.prefix(3) {
            let region = BallFinder.flightRegion(rest: found, faceOn: faceOn, focal: picture.focal, width: width, height: height)
            var flight = BallFinder.Flight(rest: found, impact: guess, faceOn: faceOn)
            let behind = backdrop(region)
            for frame in from...until {
                flight.add(picture(frame: frame, region: region, backdrop: behind))
            }
            if let solved = flight.solve(picture: picture, camera: camera, golferSide: golferSide, scan: scanKnown ? scan : nil) {
                return (found, solved.launch, solved.path)
            }
        }
        return (candidates.first, nil, [])
    }
}
