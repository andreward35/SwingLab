import Foundation
import CoreGraphics

/// EXPERIMENTAL. Follows the ball after impact from a start point you tap.
///
/// It looks for a small spot that differs from both the frame before and the frame after,
/// first inside a cone in the direction the ball should launch, then near where the last
/// two sightings predict it will be. It gives up after a few misses in a row.
///
/// It will lose the ball against bright sky, at long distance (the ball is smaller than a
/// pixel), with a hand-held camera, or when something else moves through the same patch.
/// It draws a path on the video; it does NOT measure speed, carry or spin.
enum BallTracer {

    static func trace(url: URL, start: CGPoint, impactTime: Double, pose: PoseTrack?,
                      faceOn: Bool, leftHanded: Bool,
                      progress: (@Sendable (Double) -> Void)? = nil) async throws -> BallTrack {
        var window: [LumaFrame] = []
        var mappers: [FrameMapper] = []
        var points: [BallPoint] = []

        var position: (x: Double, y: Double)?       // upright pixels
        var velocity = (x: 0.0, y: 0.0)
        var started = false
        var misses = 0
        var framesWaiting = 0
        let targetDir: Double = leftHanded ? -1 : 1

        try await LumaReader.read(url: url, from: max(0, impactTime - 0.1), to: nil, targetFPS: 60,
                                  progress: progress) { frame, mapper in
            window.append(frame)
            mappers.append(mapper)
            if window.count > 3 { window.removeFirst(); mappers.removeFirst() }
            guard window.count == 3 else { return true }
            let previous = window[0], current = window[1], next = window[2]
            let map = mappers[1]
            let W = map.uprightWidth
            let H = map.uprightHeight
            if position == nil { position = (Double(start.x) * W, Double(start.y) * H) }
            guard let pos = position else { return true }

            var mask: BodyMask?
            var aspect = W / H
            if let pose, let pf = pose.frame(nearest: current.t), abs(pf.t - current.t) < 0.05 {
                aspect = pose.aspect
                mask = BodyMask(frame: pf, aspect: aspect, torso: 0.2)
            }

            let centre = started ? (x: pos.x + velocity.x, y: pos.y + velocity.y) : pos
            let speed = hypot(velocity.x, velocity.y)
            let radius = started ? max(0.012 * H, 0.7 * speed) : 0.22 * H
            let step = 2.0

            var bestValue = 14              // minimum brightness change to count
            var bestPoint: (x: Double, y: Double)?

            var y = centre.y - radius
            while y <= centre.y + radius {
                var x = centre.x - radius
                while x <= centre.x + radius {
                    defer { x += step }
                    let ox = x - centre.x, oy = y - centre.y
                    guard ox * ox + oy * oy <= radius * radius else { continue }
                    let u = x / W, v = y / H
                    guard map.inside(u: u, v: v) else { continue }

                    let mx = x - pos.x, my = y - pos.y
                    let moved = hypot(mx, my)
                    if !started {
                        // The first sighting must be clear of the tee and inside the launch cone.
                        guard moved >= 0.02 * H else { continue }
                        if faceOn {
                            let elevation = atan2(-my, mx * targetDir) * 180 / .pi
                            guard elevation > 3, elevation < 55 else { continue }
                        } else {
                            let fromVertical = atan2(abs(mx), -my) * 180 / .pi
                            guard fromVertical < 30 else { continue }
                        }
                    } else if speed > 2, moved > 2 {
                        // Later sightings must keep roughly the same heading.
                        let cosine = (mx * velocity.x + my * velocity.y) / (moved * speed)
                        guard cosine > 0.6 else { continue }
                    }
                    if let mask, mask.contains(CGPoint(x: u * aspect, y: v)) { continue }

                    let (px, py) = map.pixel(u: u, v: v)
                    let c = current.mean3(px, py)
                    let d = min(abs(c - previous.mean3(px, py)), abs(c - next.mean3(px, py)))
                    if d > bestValue {
                        bestValue = d
                        bestPoint = (x, y)
                    }
                }
                y += step
            }

            if let found = bestPoint {
                let newVelocity = (x: found.x - pos.x, y: found.y - pos.y)
                velocity = started
                    ? (x: 0.5 * velocity.x + 0.5 * newVelocity.x, y: 0.5 * velocity.y + 0.5 * newVelocity.y)
                    : newVelocity
                position = found
                if !started {
                    points.append(BallPoint(t: impactTime, x: Double(start.x), y: Double(start.y)))
                }
                started = true
                misses = 0
                points.append(BallPoint(t: current.t, x: found.x / W, y: found.y / H))
            } else if started {
                misses += 1
                position = (pos.x + velocity.x, pos.y + velocity.y)
                if misses > 4 { return false }
            } else {
                framesWaiting += 1
                if framesWaiting > 40 { return false }
            }
            return true
        }
        return BallTrack(points: points)
    }
}
