import Foundation

/// A piece of one video picture, the right way up, as plain brightness values. `x0`, `y0`
/// say where its top left corner sits in the whole picture, in pixels.
struct BallPicture: Sendable {
    var t: Double
    var x0: Int
    var y0: Int
    var width: Int
    var height: Int
    var pixels: [UInt8]
}

/// A rectangle of the picture, in pixels.
struct BallRegion: Sendable, Equatable {
    var x0: Int
    var y0: Int
    var width: Int
    var height: Int

    init(x0: Double, y0: Double, x1: Double, y1: Double, pictureWidth: Int, pictureHeight: Int) {
        let a = max(0, min(pictureWidth - 1, Int(x0.rounded(.down))))
        let b = max(0, min(pictureHeight - 1, Int(y0.rounded(.down))))
        let c = max(a + 1, min(pictureWidth, Int(x1.rounded(.up))))
        let d = max(b + 1, min(pictureHeight, Int(y1.rounded(.up))))
        self.x0 = a
        self.y0 = b
        width = c - a
        height = d - b
    }
}

/// Finds the ball in the pictures round impact, closely enough to measure its launch.
///
/// Nothing is tapped. The ball at rest is the small bright round thing near the golfer's
/// feet that is there before impact and gone after it. Its flight is whatever bright thing
/// then leaves that spot along a path a ball could take: of everything that moves in those
/// pictures (the club, the golfer, a tee) only the ball fits such a path for long.
enum BallFinder {

    // MARK: Where to look

    /// The strip of ground where the ball can be, from where the golfer stands. `ankleY`,
    /// `hipX` and `torso` are in pixels of the whole picture.
    static func restRegion(hipX: Double, ankleY: Double, torso: Double, width: Int, height: Int) -> BallRegion {
        // A driver's ball is well over a metre from the golfer's hips, and a torso bent
        // toward it looks shorter than it is: on the first real clip the ball was 2.7
        // torso lengths out.
        BallRegion(x0: hipX - 4.2 * torso, y0: ankleY - 0.6 * torso, x1: hipX + 4.2 * torso, y1: ankleY + 0.9 * torso,
                   pictureWidth: width, pictureHeight: height)
    }

    /// Fewer pictures a second than this and the ball is in too few of them: on small
    /// broadcast clips at thirty a second the fit took clutter for a ball and gave it a speed.
    static let leastPicturesPerSecond = 50.0
    /// A ball narrower than this in the picture cannot say how far away it is.
    static let leastBallWidth = 6.0

    /// Which way the golfer faces across the picture, down the line: +1 to its right, -1 to
    /// its left, 0 when it cannot be told. A golfer bends toward the ball, so the shoulders
    /// are on the ball's side of the hips.
    static func facing(shoulderX: Double, hipX: Double, torso: Double) -> Double {
        let lean = (shoulderX - hipX) / max(1, torso)
        return abs(lean) < 0.12 ? 0 : (lean > 0 ? 1 : -1)
    }

    /// How far out in front of the hips the golfer's own ball can be, down the line, in
    /// torso lengths: a driver's was 2.7 out on the first real clips.
    static let reachDownTheLine = 0.4...3.4
    /// Face-on the ball is between the feet or just outside the lead one.
    static let reachFaceOn = 1.5

    /// Whether a ball at (x, y) can be this golfer's own. At a range the next golfer's ball
    /// can leave the ground at the same moment (and did, in a made-up practice swing, get
    /// measured as ours): theirs is behind our golfer's back or far out in front. Face-on
    /// the ball is nearer the camera than the feet, so lower in the picture than the ankles.
    static func ownBall(x: Double, y: Double, hipX: Double, ankleY: Double, torso: Double, faceOn: Bool, facing: Double) -> Bool {
        let across = (x - hipX) / max(1, torso)
        if faceOn {
            return abs(across) <= reachFaceOn && y >= ankleY - 0.15 * torso
        }
        if facing == 0 { return abs(across) <= reachDownTheLine.upperBound }
        return reachDownTheLine.contains(across * facing)
    }

    /// How wide a ball could look, from the golfer's size: a torso is about half a metre.
    static func ballWidths(torso: Double) -> ClosedRange<Double> {
        let like = torso * BallFlight.ballDiameter / 0.5
        return max(leastBallWidth, like * 0.45)...max(leastBallWidth + 2, like * 2.4)
    }

    /// The part of the picture the ball can fly through. Down the line that is everything
    /// above it and to either side of where the camera points; face-on a band across the
    /// picture from under the ball to well above it.
    static func flightRegion(rest: BallRest, faceOn: Bool, focal: Double, width: Int, height: Int) -> BallRegion {
        let margin = 4 * rest.diameter + 8
        if faceOn {
            return BallRegion(x0: 0, y0: rest.y - 0.75 * focal, x1: Double(width), y1: rest.y + margin,
                              pictureWidth: width, pictureHeight: height)
        }
        let middle = Double(width) / 2
        let reach = 0.42 * focal
        return BallRegion(x0: min(rest.x, middle - reach) - margin, y0: 0, x1: max(rest.x, middle + reach) + margin,
                          y1: rest.y + margin, pictureWidth: width, pictureHeight: height)
    }

    // MARK: The ball at rest

    /// Collects the pictures of the ground before and after impact. Give it every picture
    /// from about a sixth of a second before the expected impact to a fifth after.
    struct Rest {
        let impact: Double
        private var before: [Int32] = []
        private var after: [Int32] = []
        private var beforeCount = 0
        private var afterCount = 0
        private var x0 = 0, y0 = 0, width = 0, height = 0

        init(impact: Double) { self.impact = impact }

        /// What a pixel's own width and a typical lens and video blur add to how far a
        /// ball's brightness spreads, in pixels squared.
        static let blurSpread = 0.4
        static let beforeWindow: ClosedRange<Double> = -0.17 ... -0.06
        static let afterWindow: ClosedRange<Double> = 0.08...0.2

        mutating func add(_ p: BallPicture) {
            let dt = p.t - impact
            let isBefore = Self.beforeWindow.contains(dt), isAfter = Self.afterWindow.contains(dt)
            guard isBefore || isAfter else { return }
            if width == 0 {
                (x0, y0, width, height) = (p.x0, p.y0, p.width, p.height)
                before = [Int32](repeating: 0, count: width * height)
                after = before
            }
            guard p.width == width, p.height == height, p.pixels.count == width * height else { return }
            if isBefore {
                for i in 0..<p.pixels.count { before[i] += Int32(p.pixels[i]) }
                beforeCount += 1
            } else {
                for i in 0..<p.pixels.count { after[i] += Int32(p.pixels[i]) }
                afterCount += 1
            }
        }

        var pictures: (before: Int, after: Int) { (beforeCount, afterCount) }

        /// The ball, or nil when nothing ball-like left the ground at impact. `near` is a
        /// spot the golfer tapped, when they did; `isBody` says whether a pixel is on the golfer.
        func find(widths: ClosedRange<Double>, near: (x: Double, y: Double)? = nil,
                  isBody: (Double, Double) -> Bool = { _, _ in false }) -> BallRest? {
            candidates(widths: widths, near: near, isBody: isBody).first
        }

        /// Everything ball-like that left the ground at impact, the likeliest first. A real
        /// picture can hold more than one (the white of a shoe that turned), so the flight
        /// decides: the ball is the one something then flies away from.
        func candidates(widths: ClosedRange<Double>, near: (x: Double, y: Double)? = nil,
                        isBody: (Double, Double) -> Bool = { _, _ in false }) -> [BallRest] {
            guard beforeCount >= 2, afterCount >= 2, width > 8, height > 8 else { return [] }
            var gone = [Float](repeating: 0, count: width * height)
            for i in 0..<gone.count {
                gone[i] = Float(before[i]) / Float(beforeCount) - Float(after[i]) / Float(afterCount)
            }
            let threshold: Float = 14
            var seen = [Bool](repeating: false, count: gone.count)
            var stack: [Int] = []
            var all: [(score: Double, rest: BallRest)] = []
            for start in 0..<gone.count where gone[start] > threshold && !seen[start] {
                // One patch of ground that got darker.
                var members: [Int] = []
                var minX = width, maxX = 0, minY = height, maxY = 0
                stack.append(start)
                seen[start] = true
                while let i = stack.popLast() {
                    members.append(i)
                    let x = i % width, y = i / width
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                    if members.count > 40_000 { continue }
                    if x > 0, !seen[i - 1], gone[i - 1] > threshold { seen[i - 1] = true; stack.append(i - 1) }
                    if x < width - 1, !seen[i + 1], gone[i + 1] > threshold { seen[i + 1] = true; stack.append(i + 1) }
                    if y > 0, !seen[i - width], gone[i - width] > threshold { seen[i - width] = true; stack.append(i - width) }
                    if y < height - 1, !seen[i + width], gone[i + width] > threshold { seen[i + width] = true; stack.append(i + width) }
                }
                let boxW = Double(maxX - minX + 1), boxH = Double(maxY - minY + 1)
                guard boxW <= widths.upperBound * 1.4, boxH <= widths.upperBound * 1.4,
                      max(boxW, boxH) >= widths.lowerBound * 0.6 else { continue }
                // Roundish: a ball, or the lit half of one. Not a line and not a ring.
                guard boxW / boxH > 0.4, boxW / boxH < 2.5,
                      Double(members.count) > 0.4 * boxW * boxH * .pi / 4 else { continue }
                // How bright the ball was: the upper quarter of its patch.
                let values: [Float] = members.map { gone[$0] }.sorted()
                let top: ArraySlice<Float> = values.suffix(max(1, values.count / 4))
                let plateau = Double(top.reduce(0, +)) / Double(top.count)
                guard plateau > Double(threshold) * 1.5 else { continue }
                // Its middle: where its brightness is centred, as for every later sighting.
                // Its width, one of two ways. In sunshine only part of a ball is lit (on the
                // first real clip the lower half was darker than the grass). The lit part of
                // a ball, be it a half or a sliver, spreads along its longest line exactly as
                // the whole ball would, so the width is four times that spread. In flat
                // light the whole ball shows as a disc, and its area says more: blur spreads
                // the ball's brightness without losing any, so the area does not grow with
                // blur, where the spread does.
                let pad = 2
                var positive = 0.0, sx = 0.0, sy = 0.0
                for y in max(0, minY - pad)...min(height - 1, maxY + pad) {
                    for x in max(0, minX - pad)...min(width - 1, maxX + pad) {
                        let v = Double(gone[y * width + x])
                        guard v > Double(threshold) / 2 else { continue }
                        let w = min(1, v / plateau)
                        positive += w
                        sx += w * Double(x)
                        sy += w * Double(y)
                    }
                }
                guard positive > 0 else { continue }
                let mx = sx / positive, my = sy / positive
                var xx = 0.0, yy = 0.0, xy = 0.0
                for y in max(0, minY - pad)...min(height - 1, maxY + pad) {
                    for x in max(0, minX - pad)...min(width - 1, maxX + pad) {
                        let v = Double(gone[y * width + x])
                        guard v > Double(threshold) / 2 else { continue }
                        let w = min(1, v / plateau)
                        xx += w * (Double(x) - mx) * (Double(x) - mx)
                        yy += w * (Double(y) - my) * (Double(y) - my)
                        xy += w * (Double(x) - mx) * (Double(y) - my)
                    }
                }
                xx /= positive; yy /= positive; xy /= positive
                let half = (((xx - yy) / 2) * ((xx - yy) / 2) + xy * xy).squareRoot()
                let longest = (xx + yy) / 2 + half, shortest = (xx + yy) / 2 - half
                var diameter: Double
                if shortest > 0.8 * longest {
                    // A whole disc: its area, soft edge and all.
                    var sum = 0.0
                    for y in max(0, minY - 3)...min(height - 1, maxY + 3) {
                        for x in max(0, minX - 3)...min(width - 1, maxX + 3) { sum += Double(gone[y * width + x]) }
                    }
                    guard sum > 0 else { continue }
                    diameter = 2 * (sum / plateau / .pi).squareRoot()
                } else {
                    // Part of a ball: the spread along its longest line, less what a pixel's
                    // own width and a typical blur add to it.
                    diameter = 4 * max(0.1, longest - Self.blurSpread).squareRoot()
                }
                guard widths.contains(diameter) else { continue }
                let cx = mx + Double(x0) + 0.5, cy = my + Double(y0) + 0.5
                guard !isBody(cx, cy) else { continue }
                var score = plateau
                if let near {
                    let away = ((cx - near.x) * (cx - near.x) + (cy - near.y) * (cy - near.y)).squareRoot()
                    guard away < 6 * widths.upperBound else { continue }
                    score = plateau / (1 + away / widths.upperBound)
                }
                all.append((score, BallRest(x: cx, y: cy, diameter: diameter)))
            }
            return all.sorted { $0.score > $1.score }.prefix(4).map { $0.rest }
        }
    }

    // MARK: The ball in flight

    /// Looks through the pictures from before impact to as long after as the ball may be
    /// seen, and notes every small bright thing that was not there before.
    struct Flight {
        let rest: BallRest
        let impact: Double
        let faceOn: Bool
        /// What was seen in each picture after impact, and when.
        private(set) var frames: [(t: Double, seen: [BallSighting])] = []
        /// The first picture in which the ball was no longer at rest.
        private(set) var goneAt: Double?
        private(set) var lastStill: Double?
        private var sum: [Int32] = []
        private var count = 0
        private var background: [Int16] = []
        private var x0 = 0, y0 = 0, width = 0, height = 0
        private var restLevel = 0.0
        private var missing = 0

        init(rest: BallRest, impact: Double, faceOn: Bool) {
            self.rest = rest
            self.impact = impact
            self.faceOn = faceOn
        }

        /// Pictures this long before the expected impact make the background.
        static let backgroundUntil = -0.05

        private func level(_ p: BallPicture) -> Double {
            // The middle of the resting ball.
            let r = max(1, Int(rest.diameter * 0.3))
            let cx = Int(rest.x) - x0, cy = Int(rest.y) - y0
            let top = max(0, cy - r), bottom = min(height - 1, cy + r)
            let left = max(0, cx - r), right = min(width - 1, cx + r)
            guard top <= bottom, left <= right else { return 0 }
            var total = 0, n = 0
            for y in top...bottom {
                for x in left...right {
                    total += Int(p.pixels[y * width + x])
                    n += 1
                }
            }
            return n > 0 ? Double(total) / Double(n) : 0
        }

        mutating func add(_ p: BallPicture, isBody: (Double, Double) -> Bool = { _, _ in false }) {
            if width == 0 {
                (x0, y0, width, height) = (p.x0, p.y0, p.width, p.height)
                sum = [Int32](repeating: 0, count: width * height)
            }
            guard p.width == width, p.height == height, p.pixels.count == width * height else { return }
            if p.t - impact < Self.backgroundUntil {
                for i in 0..<p.pixels.count { sum[i] += Int32(p.pixels[i]) }
                count += 1
                restLevel += level(p)
                return
            }
            guard count >= 2 else { return }
            if background.isEmpty {
                background = sum.map { Int16($0 / Int32(count)) }
                restLevel /= Double(count)
                sum = []
            }
            // Is the ball still where it was? Its spot goes dark when it leaves.
            let groundDrop = 12.0
            if goneAt == nil {
                if level(p) < restLevel - groundDrop {
                    missing += 1
                    if missing >= 2 { goneAt = frames.last?.t ?? p.t }
                } else {
                    missing = 0
                    lastStill = p.t
                    frames.removeAll()
                }
            }
            // Bright things that were not there before.
            let threshold = 14
            let ballArea = rest.diameter * rest.diameter * .pi / 4
            // A ball smeared along its path covers more than a ball; a club or a leg far more.
            let largest = Int(ballArea * (faceOn ? 14 : 5)) + 24
            var seenMap = [Bool](repeating: false, count: width * height)
            var stack: [Int] = []
            var found: [BallSighting] = []
            p.pixels.withUnsafeBufferPointer { px in
                for start in 0..<(width * height) where !seenMap[start] && Int(px[start]) - Int(background[start]) > threshold {
                    var n = 0
                    var total = 0.0, sx = 0.0, sy = 0.0
                    var tooBig = false, cut = false
                    stack.append(start)
                    seenMap[start] = true
                    while let i = stack.popLast() {
                        let x = i % width, y = i / width
                        let v = Double(Int(px[i]) - Int(background[i]))
                        n += 1
                        total += v
                        sx += v * Double(x)
                        sy += v * Double(y)
                        if n > largest { tooBig = true }
                        // A ball half out of the picture has its middle in the wrong place.
                        if x == 0 || y == 0 || x == width - 1 || y == height - 1 { cut = true }
                        if x > 0, !seenMap[i - 1], Int(px[i - 1]) - Int(background[i - 1]) > threshold { seenMap[i - 1] = true; stack.append(i - 1) }
                        if x < width - 1, !seenMap[i + 1], Int(px[i + 1]) - Int(background[i + 1]) > threshold { seenMap[i + 1] = true; stack.append(i + 1) }
                        if y > 0, !seenMap[i - width], Int(px[i - width]) - Int(background[i - width]) > threshold { seenMap[i - width] = true; stack.append(i - width) }
                        if y < height - 1, !seenMap[i + width], Int(px[i + width]) - Int(background[i + width]) > threshold { seenMap[i + width] = true; stack.append(i + width) }
                    }
                    guard !tooBig, !cut, total > 0, n >= 2 || rest.diameter < 6 else { continue }
                    let cx = sx / total + Double(x0) + 0.5, cy = sy / total + Double(y0) + 0.5
                    // Not the golfer, and not the ball caught while still leaving its spot:
                    // part of that smear lies over where the ball rested and cannot be
                    // seen, so its middle is not where the ball was.
                    let away = ((cx - rest.x) * (cx - rest.x) + (cy - rest.y) * (cy - rest.y)).squareRoot()
                    guard away > rest.diameter * 1.8, !isBody(cx, cy) else { continue }
                    found.append(BallSighting(t: p.t, x: cx, y: cy, strength: total))
                }
            }
            found.sort { $0.strength > $1.strength }
            frames.append((t: p.t, seen: Array(found.prefix(60))))
        }

        /// How fast the pictures came, from their own times.
        var picturesPerSecond: Double {
            guard frames.count >= 2 else { return 240 }
            return Double(frames.count - 1) / max(1e-4 * Double(frames.count - 1), frames[frames.count - 1].t - frames[0].t)
        }

        /// Makes the launch of what was seen, or nil when no ball's flight is in it.
        /// `golferSide` is -1 when the golfer stands to the picture's left of the ball, +1
        /// to its right.
        func solve(picture: BallFlight.Picture, camera: BallCamera, golferSide: Double,
                   scan: BallScan? = nil) -> (launch: BallLaunch, path: [BallSighting])? {
            guard let goneAt, frames.count >= 3, picturesPerSecond >= BallFinder.leastPicturesPerSecond else { return nil }
            let step = 1 / picturesPerSecond
            let earliest = (lastStill ?? goneAt - step) - step
            let scale = max(picture.width, picture.height) / 1920
            // A real picture is full of things that changed and then stayed changed: a
            // shadow that moved, a tee knocked over, a shoe that turned. A ball in flight is
            // never in the same place twice, so whatever is seen again at one spot a
            // twentieth of a second apart is not the ball.
            let frames: [(t: Double, seen: [BallSighting])] = self.frames.map { frame in
                let moving = frame.seen.filter { s in
                    !self.frames.contains { other in
                        abs(other.t - frame.t) >= 0.045 && other.seen.contains { abs($0.x - s.x) < 2.5 && abs($0.y - s.y) < 2.5 }
                    }
                }
                return (t: frame.t, seen: Array(moving.prefix(8)))
            }
            // At sixty pictures a second a tenth of a second is only six of them.
            let window = max(BallFlight.launchWindow, 8.5 * step)
            let early = frames.filter { $0.t >= goneAt - step * 0.5 && $0.t <= goneAt + window }
            guard early.count >= 3 else { return nil }
            let tolerance = max(1.5, 2.5 * scale)
            // Down the line the ball is in twenty-odd pictures at 240 a second and must be
            // found in five; at sixty a second there are only six or so, and four will do.
            let need = faceOn ? 3 : (early.count >= 12 ? 5 : 4)

            func inliers(_ fit: BallFlight.Fit, within: Double) -> [BallSighting] {
                var out: [BallSighting] = []
                let restRay = picture.ray(x: rest.x, y: rest.y)
                let level = BallFlight.Level(camera: camera)
                let depth = BallFlight.depth(of: rest, picture: picture)
                for frame in early {
                    var nearest: (d: Double, s: BallSighting)?
                    for s in frame.seen {
                        let tau = BallFlight.caught(s, picture: picture, scan: scan) - fit.impact
                        guard tau > 0, let p = picture.pixel(BallFlight.ray(rest: restRay, velocity: fit.velocity, after: tau,
                                                                             depth: depth, level: level)) else { continue }
                        let d = ((p.x - s.x) * (p.x - s.x) + (p.y - s.y) * (p.y - s.y)).squareRoot()
                        if d < within, d < (nearest?.d ?? .infinity) { nearest = (d, s) }
                    }
                    if let nearest { out.append(nearest.s) }
                }
                return out
            }

            // A few early sightings make a guess at the flight; the guess that most other
            // sightings agree with is the ball. Face-on two sightings pin a flight. Down
            // the line it takes three (two cannot tell a fast ball seen late from a slow one
            // seen early): one from the first pictures, one from the middle, one from the last.
            func from(_ s: BallSighting) -> Double {
                ((s.x - rest.x) * (s.x - rest.x) + (s.y - rest.y) * (s.y - rest.y)).squareRoot()
            }
            // How far `b` sits from the line out of the resting ball through `far`.
            func offLine(_ b: BallSighting, _ far: BallSighting) -> Double {
                abs((b.x - rest.x) * (far.y - rest.y) - (b.y - rest.y) * (far.x - rest.x)) / max(from(far), 1e-6)
            }
            var guesses: [[BallSighting]] = []
            if faceOn {
                let firstFew = Array(early.prefix(6))
                for i in 0..<firstFew.count {
                    for j in (i + 1)..<max(firstFew.count, i + 1) {
                        for a in firstFew[i].seen.prefix(5) {
                            for b in firstFew[j].seen.prefix(5) where from(b) > from(a) && offLine(a, b) < max(4 * tolerance, 0.06 * from(a)) {
                                guesses.append([a, b])
                            }
                        }
                    }
                }
            } else {
                // The first and the last of the three are picked first: both on one line out
                // of the resting ball, the later one further along it. Then any sighting
                // between them in time and place. The ball is often missing from a picture
                // or two (against sand or sky, behind the club), so no picture is required.
                let gap = max(2, early.count / 5)
                for i in 0..<early.count {
                    for k in (i + gap)..<max(early.count, i + gap) {
                        for a in early[i].seen {
                            for c in early[k].seen where from(c) > from(a) && offLine(a, c) < max(4 * tolerance, 0.06 * from(a)) {
                                for j in (i + 1)..<k {
                                    for b in early[j].seen where from(b) > from(a) && from(b) < from(c) && offLine(b, c) < 4 * tolerance {
                                        guesses.append([a, b, c])
                                    }
                                }
                            }
                        }
                    }
                }
            }
            var best: (fit: BallFlight.Fit, agree: [BallSighting])?
            for guess in guesses.prefix(8000) {
                guard let fit = BallFlight.fit(rest: rest, sightings: guess, picture: picture, camera: camera,
                                               faceOn: faceOn, earliest: earliest, latest: guess[0].t, scan: scan),
                      BallFlight.launch(from: fit, rest: rest, picture: picture, camera: camera, faceOn: faceOn,
                                        golferSide: golferSide) != nil else { continue }
                let agree = inliers(fit, within: 2.5 * tolerance)
                if agree.count > (best?.agree.count ?? 0) { best = (fit, agree) }
            }
            guard var chosen = best, chosen.agree.count >= need else { return nil }
            // Fit again to everything that agreed, twice, each time looking a little closer.
            for within in [2.0 * tolerance, 1.5 * tolerance] {
                guard let firstTime = chosen.agree.first?.t,
                      let again = BallFlight.fit(rest: rest, sightings: chosen.agree, picture: picture, camera: camera,
                                                 faceOn: faceOn, earliest: earliest, latest: firstTime, scan: scan) else { break }
                let agree = inliers(again, within: within)
                guard agree.count >= need else { break }
                chosen = (again, agree)
            }
            guard chosen.agree.count >= need,
                  let firstTime = chosen.agree.first?.t,
                  let fit = BallFlight.fit(rest: rest, sightings: chosen.agree, picture: picture, camera: camera,
                                           faceOn: faceOn, earliest: earliest, latest: firstTime, scan: scan),
                  var launch = BallFlight.launch(from: fit, rest: rest, picture: picture, camera: camera, faceOn: faceOn,
                                                 golferSide: golferSide) else { return nil }
            launch.sightings = chosen.agree.count
            var path = chosen.agree
            launch.followedFor = (path.last?.t ?? fit.impact) - fit.impact

            // Follow the ball on for as long as it can be seen, to see whether it curves.
            if !faceOn {
                let restRay = picture.ray(x: rest.x, y: rest.y)
                let level = BallFlight.Level(camera: camera)
                let depth = BallFlight.depth(of: rest, picture: picture)
                var drift = (x: 0.0, y: 0.0)
                var lastSeen = path.last?.t ?? fit.impact
                var sides: [Double] = []
                for frame in frames where frame.t > lastSeen {
                    if frame.t - lastSeen > 0.12 { break }
                    let tau = frame.t - fit.impact
                    guard let p = picture.pixel(BallFlight.ray(rest: restRay, velocity: fit.velocity, after: tau,
                                                               depth: depth, level: level)) else { break }
                    let gate = (3 + 14 * tau) * max(scale, 0.5)
                    var nearest: (d: Double, s: BallSighting)?
                    for s in frame.seen {
                        let dx = s.x - (p.x + drift.x), dy = s.y - (p.y + drift.y)
                        let d = (dx * dx + dy * dy).squareRoot()
                        if d < gate, d < (nearest?.d ?? .infinity) { nearest = (d, s) }
                    }
                    guard let hit = nearest?.s else { continue }
                    drift.x += 0.35 * (hit.x - p.x - drift.x)
                    drift.y += 0.35 * (hit.y - p.y - drift.y)
                    path.append(hit)
                    lastSeen = frame.t
                    if let side = BallFlight.sideways(of: hit, fit: fit, rest: rest, picture: picture, camera: camera, scan: scan) {
                        sides.append(side)
                    }
                }
                launch.followedFor = lastSeen - fit.impact
                if launch.followedFor >= 0.3, sides.count >= 9 {
                    let last = sides.suffix(9).sorted()
                    let side = last[last.count / 2]
                    launch.curve = golferSide < 0 ? side : -side
                }
            }
            return (launch, path)
        }
    }
}
