import Foundation
import CoreGraphics

extension FrameMapper {
    /// A piece of a stored picture, turned the right way up.
    func upright(_ frame: LumaFrame, region: BallRegion) -> BallPicture {
        var out = [UInt8](repeating: 0, count: region.width * region.height)
        let w = width, h = height
        frame.pixels.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                for row in 0..<region.height {
                    let yu = row + region.y0
                    for column in 0..<region.width {
                        let xu = column + region.x0
                        var sx = xu, sy = yu
                        switch orientation {
                        case .up: break
                        case .right: sx = yu; sy = h - 1 - xu
                        case .left: sx = w - 1 - yu; sy = xu
                        case .down: sx = w - 1 - xu; sy = h - 1 - yu
                        }
                        if sx >= 0, sx < w, sy >= 0, sy < h { dst[row * region.width + column] = src[sy * w + sx] }
                    }
                }
            }
        }
        return BallPicture(t: frame.t, x0: region.x0, y0: region.y0, width: region.width, height: region.height, pixels: out)
    }
}

/// Measures the ball's launch from a clip: reads the pictures round impact at the clip's
/// full speed and hands them to `BallFinder`. Nothing is tapped. EXPERIMENTAL: the sums are
/// checked on made-up shots only; no real shot has been compared with a launch monitor.
enum BallMeasure {

    struct Outcome {
        var measured: BallMeasured?
        /// What happened, in events and numbers, for the Diagnostics text.
        var note: String
    }

    /// Where the golfer stands, as shares of the picture: the middle of the hips across, the
    /// ankles down, and the torso's length as a share of the picture's height.
    static func stance(_ pose: PoseTrack, at time: Double) -> (hipX: Double, ankleY: Double, torso: Double, ankles: [(x: Double, y: Double)], shoulderX: Double)? {
        guard let frame = pose.frame(nearest: time) else { return nil }
        let hips = [Joint.leftHip, .rightHip].compactMap { frame.point($0) }
        let shoulders = [Joint.leftShoulder, .rightShoulder].compactMap { frame.point($0) }
        let ankles = [Joint.leftAnkle, .rightAnkle].compactMap { frame.point($0) }
        guard !hips.isEmpty, !shoulders.isEmpty, !ankles.isEmpty else { return nil }
        let hx = hips.map { Double($0.x) }.reduce(0, +) / Double(hips.count)
        let hy = hips.map { Double($0.y) }.reduce(0, +) / Double(hips.count)
        let sx = shoulders.map { Double($0.x) }.reduce(0, +) / Double(shoulders.count)
        let sy = shoulders.map { Double($0.y) }.reduce(0, +) / Double(shoulders.count)
        let torso = (((sx - hx) * pose.aspect) * ((sx - hx) * pose.aspect) + (sy - hy) * (sy - hy)).squareRoot()
        guard torso > 0.03 else { return nil }
        return (hx, ankles.map { Double($0.y) }.max() ?? hy, torso, ankles.map { (Double($0.x), Double($0.y)) }, sx)
    }

    /// A shoe is the other small white thing that can turn at impact. Nothing this near an
    /// ankle is the ball: down the line the ball is well out in front of the feet, face-on
    /// it is between them but nearer the camera, so lower in the picture.
    static func nearFeet(x: Double, y: Double, ankles: [(x: Double, y: Double)], torso: Double, faceOn: Bool,
                         width: Double, height: Double) -> Bool {
        let reach = (faceOn ? 0.35 : 0.8) * torso * height
        return ankles.contains { ankle in
            let dx = x - ankle.x * width, dy = y - ankle.y * height
            return (dx * dx + dy * dy).squareRoot() < reach
        }
    }

    static func measure(url: URL, impactTime: Double, pose: PoseTrack, faceOn: Bool, camera: BallCamera,
                        near tap: CGPoint? = nil) async throws -> Outcome {
        guard let stance = stance(pose, at: impactTime) else { return Outcome(measured: nil, note: "the golfer's feet were not seen") }

        // The golfer's body, so nothing on it is taken for the ball.
        var maskAt = -1
        var mask: BodyMask?
        var size = (w: 0.0, h: 0.0)
        func onBody(_ x: Double, _ y: Double, _ t: Double) -> Bool {
            guard size.w > 0, let i = pose.index(nearest: t) else { return false }
            if i != maskAt {
                maskAt = i
                mask = BodyMask(frame: pose.frames[i], aspect: pose.aspect, torso: stance.torso)
            }
            return mask?.contains(CGPoint(x: x / size.w * pose.aspect, y: y / size.h)) ?? false
        }

        // First the ground: what was there before impact and gone after it.
        var ground = BallFinder.Rest(impact: impactTime)
        var groundRegion: BallRegion?
        var torsoPixels = 0.0
        try await LumaReader.read(url: url, from: max(0, impactTime - 0.19), to: impactTime + 0.22, targetFPS: 2000) { frame, mapper in
            let dt = frame.t - impactTime
            guard BallFinder.Rest.beforeWindow.contains(dt) || BallFinder.Rest.afterWindow.contains(dt) else { return true }
            if groundRegion == nil {
                size = (mapper.uprightWidth, mapper.uprightHeight)
                torsoPixels = stance.torso * size.h
                groundRegion = BallFinder.restRegion(hipX: stance.hipX * size.w, ankleY: stance.ankleY * size.h, torso: torsoPixels,
                                                     width: Int(size.w), height: Int(size.h))
            }
            if let groundRegion { ground.add(mapper.upright(frame, region: groundRegion)) }
            return true
        }
        guard size.w > 0 else { return Outcome(measured: nil, note: "no pictures round impact") }
        let tapped: (x: Double, y: Double)? = tap.map { (Double($0.x) * size.w, Double($0.y) * size.h) }
        // Only a ball where this golfer's own can be: in front of them and within a club's
        // reach. A ball the golfer tapped is theirs wherever it is.
        let facing = BallFinder.facing(shoulderX: stance.shoulderX * size.w, hipX: stance.hipX * size.w, torso: torsoPixels)
        let found = ground.candidates(widths: BallFinder.ballWidths(torso: torsoPixels), near: tapped) { x, y in
            onBody(x, y, impactTime) || nearFeet(x: x, y: y, ankles: stance.ankles, torso: stance.torso, faceOn: faceOn,
                                                 width: size.w, height: size.h)
                || (tapped == nil && !BallFinder.ownBall(x: x, y: y, hipX: stance.hipX * size.w, ankleY: stance.ankleY * size.h,
                                                         torso: torsoPixels, faceOn: faceOn, facing: facing))
        }
        guard !found.isEmpty else {
            let seen = ground.pictures
            let told = facing == 0 ? "not told" : "told"
            return Outcome(measured: nil, note: "no ball found at rest where the golfer's own could be (\(seen.before) pictures before, \(seen.after) after, the way the golfer faces \(told))")
        }

        // Then the flight, at every picture the clip has. More than one thing on the ground
        // can look like a ball that left; the ball is the one something flies away from.
        let picture = BallFlight.Picture(width: size.w, height: size.h, camera: camera)
        var tried = 0
        var read = 0
        var chosen: (rest: BallRest, launch: BallLaunch, path: [BallSighting])?
        var why = ""
        for rest in found.prefix(3) {
            tried += 1
            let region = BallFinder.flightRegion(rest: rest, faceOn: faceOn, focal: picture.focal, width: Int(size.w), height: Int(size.h))
            var flight = BallFinder.Flight(rest: rest, impact: impactTime, faceOn: faceOn)
            read = 0
            try await LumaReader.read(url: url, from: max(0, impactTime - 0.19), to: impactTime + (faceOn ? 0.2 : 0.8),
                                      targetFPS: 2000) { frame, mapper in
                read += 1
                flight.add(mapper.upright(frame, region: region)) { x, y in onBody(x, y, frame.t) }
                return true
            }
            if flight.picturesPerSecond < BallFinder.leastPicturesPerSecond {
                return Outcome(measured: nil, note: String(format: "only %.0f pictures a second, too few to measure the ball", flight.picturesPerSecond))
            }
            let golferSide: Double = stance.hipX * size.w < rest.x ? -1 : 1
            if let solved = flight.solve(picture: picture, camera: camera, golferSide: golferSide) {
                chosen = (rest, solved.launch, solved.path)
                break
            }
            // Numbers for the Diagnostics text: how much there was to go on.
            let moving = flight.frames.filter { !$0.seen.isEmpty }.count
            let most = flight.frames.map { $0.seen.count }.max() ?? 0
            why = String(format: ", the spot %@, something moving in %d of %d pictures after it, %d at most in one",
                         flight.goneAt.map { String(format: "empty %.3f s from the guess", $0 - impactTime) } ?? "never empty",
                         moving, flight.frames.count, most)
        }
        guard let solved = chosen else {
            return Outcome(measured: nil, note: "\(found.count) ball-like things found at rest, none followed (\(read) pictures read\(why))")
        }
        let rest = solved.rest
        let about = String(format: "ball %.0f pixels wide, choice %d of %d, %d pictures read", rest.diameter, tried, found.count, read)
        var points: [BallPoint] = [BallPoint(t: solved.launch.impactTime, x: rest.x / size.w, y: rest.y / size.h)]
        points += solved.path.map { BallPoint(t: $0.t, x: $0.x / size.w, y: $0.y / size.h) }
        let note = String(format: "followed in %d pictures for %.2f s, %@, %.1f m away, fit %.1f pixels out, camera %@",
                          solved.launch.sightings, solved.launch.followedFor, about, solved.launch.distance, solved.launch.misfit,
                          camera.measured ? "known" : "assumed")
        return Outcome(measured: BallMeasured(points: points, launch: solved.launch), note: note)
    }
}
