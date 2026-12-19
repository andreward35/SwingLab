import Foundation
#if canImport(CoreGraphics)
import CoreGraphics      // not on the Linux machines that run the checks; Foundation has the same types there
#endif

/// Turns raw body tracking from a DOWN-THE-LINE video into swing phases, measurements and feedback.
///
/// Everything here is a 2D estimate from one camera. The limits for "off" live in Reference.swift
/// and come from professional swings, so treat findings as prompts to look at the video, not as verdicts.
struct SwingAnalyzer {
    var track: PoseTrack
    let leftHanded: Bool
    /// Optional line the golfer drew along the club shaft at address (normalised video coordinates).
    var planeLine: [CGPoint]? = nil
    /// True when the clip was filmed facing the golfer rather than down the line.
    var faceOn: Bool = false
    /// Optional club tracking for this clip.
    var club: ClubTrack? = nil
    /// Set by `analyze()` once the backswing shows which way the golfer faces (+1 or -1).
    var directionOverride: Double? = nil
    /// When the strike was heard in the clip's sound. More precise than the hands for timing impact.
    var impactSoundTime: Double? = nil
    /// Set by `analyze()` once frames where the tracker jumped to somebody else have been removed.
    var steadied = false

    /// +1 when the ball is to the right of the golfer on screen (right-hander filmed from behind).
    /// A forward bend at address of at least this many degrees is taken as showing where the ball is.
    static let leanThatShowsTheBall = 12.0

    private var ballDir: Double { directionOverride ?? (leftHanded ? -1 : 1) }
    private var lefty: Bool { ballDir < 0 }

    // MARK: Joint helpers (x is scaled by the aspect ratio so distances and angles are true)

    private func p(_ i: Int, _ joint: Joint) -> CGPoint? {
        guard let q = track.frames[i].point(joint) else { return nil }
        return CGPoint(x: q.x * track.aspect, y: q.y)
    }

    private func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
        if let a, let b { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        return a ?? b
    }

    private func shoulders(_ i: Int) -> CGPoint? { mid(p(i, .leftShoulder), p(i, .rightShoulder)) ?? p(i, .neck) }
    private func hips(_ i: Int) -> CGPoint? { mid(p(i, .leftHip), p(i, .rightHip)) ?? p(i, .root) }
    private func hands(_ i: Int) -> CGPoint? { mid(p(i, .leftWrist), p(i, .rightWrist)) }

    /// Where the hands are in every frame. Both hands hold the club, so the two wrists sit
    /// together; when the tracker puts them far apart one of them is wrong (it happens most in
    /// the blur of the downswing). Then the wrist that fits the frames around it is used alone,
    /// because averaging in the wrong one would hide the swing.
    private func handPath(torso L: Double) -> [CGPoint?] {
        let n = track.frames.count
        var out = [CGPoint?](repeating: nil, count: n)
        var agreed = [Bool](repeating: false, count: n)
        for i in 0..<n {
            let a = p(i, .leftWrist), b = p(i, .rightWrist)
            if let a, let b {
                if dist(a, b) <= 0.5 * L { out[i] = mid(a, b); agreed[i] = true }
            } else {
                out[i] = a ?? b
            }
        }
        var before = [Int?](repeating: nil, count: n)
        var after = [Int?](repeating: nil, count: n)
        var last: Int?
        for i in 0..<n { before[i] = last; if agreed[i] { last = i } }
        last = nil
        for i in stride(from: n - 1, through: 0, by: -1) { after[i] = last; if agreed[i] { last = i } }
        for i in 0..<n where out[i] == nil {
            guard let a = p(i, .leftWrist), let b = p(i, .rightWrist) else { continue }
            var expected: CGPoint?
            if let l = before[i], let r = after[i], let pl = out[l], let pr = out[r] {
                let f = CGFloat(i - l) / CGFloat(r - l)
                expected = CGPoint(x: pl.x + (pr.x - pl.x) * f, y: pl.y + (pr.y - pl.y) * f)
            } else if let k = before[i] ?? after[i] {
                expected = out[k]
            }
            guard let expected else { out[i] = mid(a, b); continue }
            out[i] = dist(a, expected) <= dist(b, expected) ? a : b
        }
        return faceOn ? withoutExcursions(out, torso: L) : out
    }

    /// Seen from the front, the hands disappear behind the head at the top of the backswing and
    /// the tracker sometimes parks a wrist somewhere else (often on a hip) until they reappear.
    /// That looks like the hands dropping to impact and coming straight back. Such a stretch
    /// starts with a jump, stays in one spot, ends with a jump and returns to where it left.
    /// Real hands passing through impact keep moving across the body, so they are left alone.
    /// The parked stretches are blanked so the path is bridged across them.
    private func withoutExcursions(_ path: [CGPoint?], torso L: Double) -> [CGPoint?] {
        var out = path
        let n = out.count
        guard n >= 3 else { return out }
        let T = track.frames.map { $0.t }
        let jump = 0.8 * L
        var i = 1
        while i < n {
            guard let b = out[i], let ia = (0..<i).last(where: { out[$0] != nil }), let a = out[ia],
                  dist(a, b) > jump else { i += 1; continue }
            var previous = b
            var end: Int?
            var j = i + 1
            while j < n, T[j] - T[i] <= 0.7 {
                if let c = out[j] {
                    if dist(previous, c) > jump, dist(a, c) < 0.5 * dist(a, b) { end = j; break }
                    if dist(b, c) > 0.3 * L { break }       // moving, so not parked
                    previous = c
                }
                j += 1
            }
            if let end {
                for k in i..<end { out[k] = nil }
                i = end
            } else {
                i += 1
            }
        }
        return out
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> Double {
        Double(hypot(a.x - b.x, a.y - b.y))
    }

    /// Average of a joint over a few frames around `i`, to steady out tracking jitter.
    /// The middle of a sorted, non-empty list. With an even count it is halfway between the two
    /// middle values, not the upper one: picking the upper one lands on the other side for a
    /// left-hander, whose picture is the mirror image, and their swing would be timed a touch
    /// differently from the same swing made right-handed.
    private static func middle(_ sorted: [CGFloat]) -> CGFloat {
        let n = sorted.count
        return n % 2 == 1 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }

    private func avg(_ f: (Int) -> CGPoint?, at i: Int, radius: Int = 2) -> CGPoint? {
        var sx = 0.0, sy = 0.0, n = 0.0
        for k in max(0, i - radius)...min(track.frames.count - 1, i + radius) {
            if let q = f(k) { sx += Double(q.x); sy += Double(q.y); n += 1 }
        }
        return n == 0 ? nil : CGPoint(x: sx / n, y: sy / n)
    }

    private func interpolate(_ raw: [CGPoint?]) -> [CGPoint?] {
        var out = raw
        var last: Int?
        for i in raw.indices {
            guard let cur = raw[i] else { continue }
            if let l = last, i - l > 1, let prev = raw[l] {
                for k in (l + 1)..<i {
                    let f = CGFloat(k - l) / CGFloat(i - l)
                    out[k] = CGPoint(x: prev.x + (cur.x - prev.x) * f, y: prev.y + (cur.y - prev.y) * f)
                }
            }
            last = i
        }
        return out
    }

    private func smooth(_ s: [CGPoint?], radius: Int = 2) -> [CGPoint?] {
        s.indices.map { i in
            guard s[i] != nil else { return nil }
            var sx: CGFloat = 0, sy: CGFloat = 0, n: CGFloat = 0
            for k in max(0, i - radius)...min(s.count - 1, i + radius) {
                if let q = s[k] { sx += q.x; sy += q.y; n += 1 }
            }
            return CGPoint(x: sx / n, y: sy / n)
        }
    }

    // MARK: Phase detection

    private struct Phases {
        var takeaway: Int
        var top: Int
        var impact: Int
        var takeawayTime: Double    // refined to a fraction of a frame
        var topTime: Double
        var impactTime: Double
        var hands: [CGPoint?]       // smoothed hand path for the whole clip
        /// When the hands arrive within a tenth of a torso length of their highest point, and
        /// when they leave it again. The time between is the pause at the top.
        var topArrive: Double? = nil
        var topLeave: Double? = nil
    }

    /// Where the lowest point falls between three equally spaced samples (-0.5...0.5 of a step).
    private func parabolaOffset(_ a: Double, _ b: Double, _ c: Double) -> Double {
        let d = a - 2 * b + c
        guard abs(d) > 1e-12 else { return 0 }
        return max(-0.5, min(0.5, 0.5 * (a - c) / d))
    }

    /// Replaces single-frame tracking glitches with the middle of the three values around them.
    private func despike(_ s: [CGPoint?]) -> [CGPoint?] {
        guard s.count >= 3 else { return s }
        var out = s
        for i in 1..<(s.count - 1) {
            guard let a = s[i - 1], let b = s[i], let c = s[i + 1] else { continue }
            out[i] = CGPoint(x: [a.x, b.x, c.x].sorted()[1], y: [a.y, b.y, c.y].sorted()[1])
        }
        return out
    }

    /// Finds takeaway, top and impact from the path of the hands:
    /// low at address -> up to about shoulder height -> back down through the address position.
    /// If the clip contains several swings (or practice swings), the fastest downswing wins.
    ///
    /// Checked against simulated swings and against about a thousand professional swings whose key
    /// moments were marked by hand (see README, "How accurate is it").
    private func detectPhases(torso L: Double) -> Phases? {
        // Smoothing steadies the timing when there are plenty of frames. At 30 fps the downswing
        // is only a handful of frames and the same smoothing wipes out the dip at impact, so
        // short downswings are measured again with a lighter touch.
        let margin = faceOn ? 0.30 : 0.15
        let steady = detectPhases(torso: L, radius: 2, lowMargin: margin)
        if let steady, steady.impact - steady.top >= 12 { return steady }
        if let light = detectPhases(torso: L, radius: 1, lowMargin: margin) ?? steady { return light }
        // Still nothing: the hands were only seen low for a frame or so at impact. Accept a
        // shallower dip, and as a last resort take the hand positions with no smoothing at all.
        return detectPhases(torso: L, radius: 1, lowMargin: 0.35) ?? detectPhases(torso: L, radius: 0, lowMargin: 0.35)
    }

    /// Backswing length as a multiple of the time from "upper body has visibly moved" to the top.
    static let backswingShareDownTheLine = 1.43
    static let backswingShareFaceOn = 1.34

    private func detectPhases(torso L: Double, radius: Int, lowMargin: Double) -> Phases? {
        let n = track.frames.count
        let rawHands = interpolate(handPath(torso: L))
        let hd = smooth(despike(rawHands), radius: radius)
        let fine = smooth(rawHands, radius: 1)      // less smoothing = less timing bias
        let sh = smooth(interpolate((0..<n).map { shoulders($0) }))
        let hp = smooth(interpolate((0..<n).map { hips($0) }))
        let T = track.frames.map { $0.t }
        // Hands (counted twice), elbows and shoulders: the parts that move first in a backswing.
        let elbowsAndShoulders: [[CGPoint?]] = [Joint.leftElbow, .rightElbow, .leftShoulder, .rightShoulder].map { joint in
            smooth(interpolate((0..<n).map { p($0, joint) }), radius: 1)
        }
        let upperBody = [fine, fine] + elbowsAndShoulders

        func isLow(_ i: Int) -> Bool {
            guard let h = hd[i], let q = hp[i] else { return false }
            return Double(h.y) > Double(q.y) - lowMargin * L
        }
        func isHigh(_ i: Int) -> Bool {
            guard let h = hd[i], let s = sh[i] else { return false }
            return Double(h.y) < Double(s.y) + 0.3 * L
        }

        var speed = [Double](repeating: 0, count: n)
        for i in 1..<n {
            let dt = T[i] - T[i - 1]
            if let a = hd[i - 1], let b = hd[i], dt > 0 { speed[i] = dist(a, b) / dt }
        }

        /// When the hands first pass below `level` (y grows downward), walking from `start`
        /// one frame at a time in direction `step` and giving up at `limit`.
        func crossing(_ level: CGFloat, from start: Int, step: Int, limit: Int) -> Double? {
            var k = start
            while k != limit, k + step >= 0, k + step < n {
                if let a = hd[k], let b = hd[k + step], a.y <= level, level < b.y {
                    let f = Double((level - a.y) / (b.y - a.y))
                    return T[k] + f * (T[k + step] - T[k])
                }
                k += step
            }
            return nil
        }

        var best: Phases?
        var bestScore = 0.0
        var lastLow: Int?
        var i = 0

        while i < n {
            if isLow(i) { lastLow = i; i += 1; continue }
            guard let lowExit = lastLow, isHigh(i), let first = hd[i] else { i += 1; continue }

            // The stretch of "hands low" frames leading up to this backswing.
            var runStart = lowExit
            while runStart > 0, isLow(runStart - 1) { runStart -= 1 }

            // Climb to the top of the backswing, then follow the hands back down.
            var j = i
            var top = i
            var topY = first.y
            var highFrames = 0
            while j < n, !isLow(j) {
                if let h = hd[j], h.y < topY { topY = h.y; top = j }
                if isHigh(j) { highFrames += 1 }
                j += 1
            }
            guard j < n else { break }      // clip ended before the hands came back down
            let topPoint = hd[top] ?? first

            // A real swing keeps the hands up for a while. A couple of frames is a tracking glitch.
            guard highFrames >= 3 else { lastLow = nil; i = j; continue }

            // Resting spot: where the hands dwelt longest shortly before this backswing. Looking
            // only at the last few moments (four times the hands' climb to the top) keeps an
            // earlier stance, a walk-in or slow camera drift out of the address position.
            let climb = T[top] - T[lowExit]
            var windowStart = lowExit
            while windowStart > runStart, T[lowExit] - T[windowStart - 1] <= 4 * climb { windowStart -= 1 }
            var found: CGPoint?
            var mostNeighbours = 0
            for k in stride(from: lowExit, through: windowStart, by: -1) {
                guard let centre = hd[k] else { continue }
                var sx = 0.0, sy = 0.0, count = 0
                for q in windowStart...lowExit {
                    if let h = hd[q], dist(h, centre) <= 0.05 * L {
                        sx += Double(h.x); sy += Double(h.y); count += 1
                    }
                }
                if count > mostNeighbours {
                    mostNeighbours = count
                    found = CGPoint(x: sx / Double(count), y: sy / Double(count))
                }
            }
            guard let rest = found, dist(rest, topPoint) > 0.5 * L else { lastLow = nil; i = j; continue }

            /// The last moment before the top when the hands were still within `r` of the resting spot.
            func leaveTime(_ r: Double) -> (Double, Int) {
                var k = top
                while k > runStart {
                    if let h = hd[k], dist(h, rest) <= r { break }
                    k -= 1
                }
                guard k < top, let a = hd[k], let b = hd[k + 1] else { return (T[k], k) }
                let da = dist(a, rest)
                let db = dist(b, rest)
                let f = db > da ? max(0, min(1, (r - da) / (db - da))) : 0
                return (T[k] + f * (T[k + 1] - T[k]), k)
            }

            // First guess at the start of the backswing, from the hands alone. Hands accelerate
            // away from rest, so distance grows roughly with time squared; timing two distances
            // (r and 4r) lets us step back to when the motion began.
            let r0 = 0.06 * L
            let (t1, k1) = leaveTime(r0)
            let (t2, _) = leaveTime(4 * r0)
            var takeawayTime = max(T[runStart], t1 - (t2 - t1))
            var takeaway = k1
            while takeaway > runStart, T[takeaway] > takeawayTime { takeaway -= 1 }

            /// The last moment before the top when the arms and shoulders, taken together, were
            /// still within `limit` torso lengths of where they sat at address.
            func upperBodyLeaves(_ limit: Double) -> Double? {
                var dwell: [Int] = []
                for q in windowStart...lowExit {
                    if let h = hd[q], dist(h, rest) <= 0.05 * L { dwell.append(q) }
                }
                guard dwell.count >= 3 else { return nil }
                let home: [CGPoint?] = upperBody.map { path in
                    let xs = dwell.compactMap { path[$0]?.x }.sorted()
                    let ys = dwell.compactMap { path[$0]?.y }.sorted()
                    return xs.isEmpty ? nil : CGPoint(x: Self.middle(xs), y: Self.middle(ys))
                }
                func moved(_ q: Int) -> Double? {
                    var sum = 0.0, count = 0.0
                    for (path, start) in zip(upperBody, home) {
                        if let now = path[q], let start { sum += dist(now, start); count += 1 }
                    }
                    return count == 0 ? nil : sum / count / L
                }
                var q = top
                while q > windowStart {
                    if let s = moved(q), s <= limit { break }
                    q -= 1
                }
                guard q < top, let a = moved(q), let b = moved(q + 1) else { return nil }
                let f = b > a ? max(0, min(1, (limit - a) / (b - a))) : 0
                return T[q] + f * (T[q + 1] - T[q])
            }

            // Impact: the moment the hands pass closest to the resting spot.
            var e = j
            var impact = j
            var bestDist = Double.infinity
            while e < n, isLow(e) {
                if let h = hd[e] {
                    let d = dist(h, rest)
                    if d < bestDist { bestDist = d; impact = e }
                }
                e += 1
            }

            let downPeak = speed[top...j].max() ?? 0
            // The downswing is several times quicker than the backswing. If it comes out slower,
            // the dip at impact was missed and this "top" is really the follow-through.
            let believable = T[impact] - T[top] < T[top] - takeawayTime
            // Three things a real swing has that a tracking glitch, a waggle or a follow-through
            // mistaken for a backswing usually lacks: it carries on up into a follow-through, the
            // hands sat still at address before it, and they travelled a long way to the top.
            // The candidate with the most of these wins; between equals, the fastest downswing.
            // (Speed alone used to decide, and a tracking jump is the fastest thing in any clip.)
            var followsThrough = false
            var k = e
            while k < n, !isLow(k) {
                if isHigh(k) { followsThrough = true; break }
                k += 1
            }
            let frameTime = n > 1 ? (T[n - 1] - T[0]) / Double(n - 1) : 0
            let restedFirst = Double(mostNeighbours) * frameTime >= 0.15 * climb
            let fullLength = dist(rest, topPoint) >= 1.2 * L
            let signs = (followsThrough ? 1.0 : 0) + (restedFirst ? 1 : 0) + (fullLength ? 1 : 0)
            let score = downPeak + 1e6 * signs
            if takeaway < top, top < impact, believable, score > bestScore {
                bestScore = score

                // Refine top and impact to a fraction of a frame on the lightly smoothed path.
                // Top of the backswing. The hands barely move near the top, so "highest frame" is
                // decided by tracking jitter and lands early. Instead, time when the hands pass two
                // heights just below the top on the way up and on the way down, and step back to
                // where each motion started (distance grows with time squared). In simulation this
                // cut the tempo error at 60 fps from about -8% to about -1%.
                // The heights are looked for from the outside in (from address going up, from
                // impact going back): seen from the front the hands hide behind the head at the
                // top and the tracking sags there, which is not the hands starting down.
                var topTime = T[top]
                let delta = CGFloat(0.1 * L)
                var estimates: [Double] = []
                var nearTop: [Double] = []
                /// When the hands are first above `level`, walking from `start` toward the top.
                func passing(_ level: CGFloat, from start: Int, step: Int) -> Double? {
                    var k = start
                    while k != top, k + step >= 0, k + step < n {
                        if let a = hd[k], let b = hd[k + step], a.y > level, b.y <= level {
                            let f = Double((a.y - level) / (a.y - b.y))
                            return T[k] + f * (T[k + step] - T[k])
                        }
                        k += step
                    }
                    return nil
                }
                for (start, step) in [(takeaway, 1), (impact, -1)] {
                    if let t1 = passing(topY + delta, from: start, step: step),
                       let t4 = passing(topY + 4 * delta, from: start, step: step) {
                        estimates.append(2 * t1 - t4)
                        nearTop.append(t1)
                    }
                }
                if estimates.count == 2 {
                    topTime = (estimates[0] + estimates[1]) / 2
                } else {
                    var fineTop = top
                    for k in max(1, top - 3)...min(n - 2, top + 3) {
                        if let a = fine[k], let b = fine[fineTop], a.y < b.y { fineTop = k }
                    }
                    if fineTop > 0, fineTop < n - 1,
                       let a = fine[fineTop - 1], let b = fine[fineTop], let c = fine[fineTop + 1] {
                        let o = parabolaOffset(Double(a.y), Double(b.y), Double(c.y))
                        let step = o >= 0 ? T[fineTop + 1] - T[fineTop] : T[fineTop] - T[fineTop - 1]
                        topTime = T[fineTop] + o * step
                    }
                }

                var impactTime = T[impact]
                var fineImpact = impact
                var fineDist = Double.infinity
                for k in max(1, impact - 3)...min(n - 2, impact + 3) {
                    if let h = fine[k] {
                        let d = dist(h, rest)
                        if d < fineDist { fineDist = d; fineImpact = k }
                    }
                }
                if fineImpact > 0, fineImpact < n - 1,
                   let a = fine[fineImpact - 1], let b = fine[fineImpact], let c = fine[fineImpact + 1] {
                    let o = parabolaOffset(dist(a, rest), dist(b, rest), dist(c, rest))
                    let step = o >= 0 ? T[fineImpact + 1] - T[fineImpact] : T[fineImpact] - T[fineImpact - 1]
                    impactTime = T[fineImpact] + o * step
                }

                if !(takeawayTime < topTime && topTime < impactTime) {
                    topTime = T[top]
                    impactTime = T[impact]
                }

                // Start of the backswing. Seen from behind, the hands first move straight at the
                // camera and hardly shift in the picture, so the hands alone read late. Arms and
                // shoulders together show the motion sooner. On about a thousand professional
                // swings they had moved 9% of a torso length a fixed share of the way into the
                // backswing, so the start is that moment stepped back by the same share.
                if let moving = upperBodyLeaves(0.09), moving < topTime {
                    let share = faceOn ? Self.backswingShareFaceOn : Self.backswingShareDownTheLine
                    takeawayTime = max(T[0], topTime - share * (topTime - moving))
                    takeaway = min(top - 1, max(0, track.index(nearest: takeawayTime) ?? takeaway))
                    while takeaway > 0, T[takeaway] > takeawayTime { takeaway -= 1 }
                }
                best = Phases(takeaway: takeaway, top: top, impact: impact,
                              takeawayTime: min(takeawayTime, T[top]), topTime: topTime, impactTime: impactTime,
                              hands: hd)
                if nearTop.count == 2, nearTop[0] < nearTop[1], estimates.count == 2 {
                    best?.topArrive = nearTop[0]
                    best?.topLeave = nearTop[1]
                }
            }
            lastLow = e - 1
            i = e
        }
        return best
    }

    // MARK: Measurements

    /// Forward bend of the torso from vertical, in degrees (positive = tilted toward the ball).
    static func spineAngle(shoulders s: CGPoint, hips h: CGPoint, leftHanded: Bool) -> Double {
        let dx = Double(s.x - h.x) * (leftHanded ? -1 : 1)
        let dy = Double(h.y - s.y)
        return atan2(dx, dy) * 180 / .pi
    }

    /// Live spine angle for one frame (used by the on-video readout).
    static func spineAngle(frame: PoseFrame, aspect: Double, leftHanded: Bool) -> Double? {
        func pt(_ j: Joint) -> CGPoint? {
            guard let q = frame.point(j) else { return nil }
            return CGPoint(x: q.x * aspect, y: q.y)
        }
        func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
            if let a, let b { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            return a ?? b
        }
        guard let s = mid(pt(.leftShoulder), pt(.rightShoulder)) ?? pt(.neck),
              let h = mid(pt(.leftHip), pt(.rightHip)) ?? pt(.root) else { return nil }
        return spineAngle(shoulders: s, hips: h, leftHanded: leftHanded)
    }

    private func spine(at i: Int) -> Double? {
        guard let s = avg(shoulders, at: i), let h = avg(hips, at: i) else { return nil }
        return Self.spineAngle(shoulders: s, hips: h, leftHanded: lefty)
    }

    /// Head position at two frames using the SAME joint for both, so a switch between
    /// nose and neck can't masquerade as movement.
    private func headPair(_ a: Int, _ b: Int) -> (CGPoint, CGPoint)? {
        for joint in [Joint.nose, Joint.neck] {
            if let pa = avg({ self.p($0, joint) }, at: a), let pb = avg({ self.p($0, joint) }, at: b) {
                return (pa, pb)
            }
        }
        return nil
    }

    private func kneeFlex(at i: Int) -> Double? {
        let sides: [(Joint, Joint, Joint)] = lefty
            ? [(.leftHip, .leftKnee, .leftAnkle), (.rightHip, .rightKnee, .rightAnkle)]
            : [(.rightHip, .rightKnee, .rightAnkle), (.leftHip, .leftKnee, .leftAnkle)]
        for (hj, kj, aj) in sides {
            guard let h = avg({ self.p($0, hj) }, at: i),
                  let k = avg({ self.p($0, kj) }, at: i),
                  let a = avg({ self.p($0, aj) }, at: i) else { continue }
            let v1 = CGPoint(x: h.x - k.x, y: h.y - k.y)
            let v2 = CGPoint(x: a.x - k.x, y: a.y - k.y)
            let cosv = Double(v1.x * v2.x + v1.y * v2.y) / max(1e-9, Double(hypot(v1.x, v1.y) * hypot(v2.x, v2.y)))
            return 180 - acos(max(-1, min(1, cosv))) * 180 / .pi
        }
        return nil
    }

    // MARK: Analyze

    /// Drops frames where the tracker latched onto somebody else (a person walking behind, a
    /// figure on a sign). A golfer's hips stay put, so a frame whose hips sit far from the hips in
    /// the frames around it is not the golfer.
    private static func steady(_ track: PoseTrack) -> PoseTrack {
        func centre(_ f: PoseFrame) -> CGPoint? {
            let a = f.point(.leftHip), b = f.point(.rightHip)
            if let a, let b { return CGPoint(x: (a.x + b.x) / 2 * track.aspect, y: (a.y + b.y) / 2) }
            guard let one = a ?? b ?? f.point(.root) else { return nil }
            return CGPoint(x: one.x * track.aspect, y: one.y)
        }
        func torso(_ f: PoseFrame) -> Double? {
            guard let c = centre(f), let s = f.point(.neck) ?? f.point(.leftShoulder) ?? f.point(.rightShoulder) else { return nil }
            return Double(hypot(s.x * track.aspect - c.x, s.y - c.y))
        }
        let centres = track.frames.map(centre)
        let lengths = track.frames.compactMap(torso).sorted()
        guard lengths.count >= 10 else { return track }
        let L = lengths[lengths.count / 2]
        var kept: [PoseFrame] = []
        for (i, frame) in track.frames.enumerated() {
            guard let c = centres[i] else { continue }
            let near = centres[max(0, i - 7)...min(centres.count - 1, i + 7)].compactMap { $0 }
            let mx = Self.middle(near.map { $0.x }.sorted())
            let my = Self.middle(near.map { $0.y }.sorted())
            if Double(hypot(c.x - mx, c.y - my)) <= 0.5 * L { kept.append(frame) }
        }
        return kept.count >= track.frames.count / 2 ? PoseTrack(aspect: track.aspect, frames: kept) : track
    }

    func analyze() -> SwingMetrics {
        if !steadied {
            var cleaned = self
            cleaned.track = Self.steady(track)
            cleaned.steadied = true
            return cleaned.analyze()
        }
        var m = SwingMetrics()
        m.version = SwingMetrics.currentVersion
        let n = track.frames.count

        let torso = (0..<n).compactMap { i -> Double? in
            guard let s = shoulders(i), let h = hips(i) else { return nil }
            return dist(s, h)
        }.sorted()

        guard n >= 20, torso.count >= 10, torso[torso.count / 2] > 0.01 else {
            m.findings = [Finding(title: "Couldn't track your body",
                                  detail: "Make sure your whole body is in frame, the camera is steady, and the light is decent. Then re-import the clip.",
                                  severity: .watch)]
            return m
        }
        let L = torso[torso.count / 2]

        guard var ph = detectPhases(torso: L) else {
            m.findings = [Finding(title: "Couldn't find a full swing",
                                  detail: "The clip needs to show you at address, the top of the backswing and impact. Keep your hands in frame and start recording a second or two before you take the club back.",
                                  severity: .watch)]
            return m
        }

        // Which way is the golfer facing? Down the line, everybody bends forward toward the ball
        // at address (the professionals: 20 to 42 degrees), so the lean tells us. It is a steadier
        // sign than the hands: a very upright backswing leaves the hands almost above where they
        // started, and three clips of a left-handed professional were read as right-handed.
        if directionOverride == nil, !faceOn,
           let s = avg(shoulders, at: ph.takeaway), let h = avg(hips, at: ph.takeaway), h.y > s.y,
           atan2(abs(Double(s.x - h.x)), Double(h.y - s.y)) * 180 / .pi >= Self.leanThatShowsTheBall {
            var resolved = self
            resolved.directionOverride = s.x > h.x ? 1 : -1
            return resolved.analyze()
        }
        // Otherwise (face-on, or filmed from an odd angle): going back, the hands always travel
        // away from the ball (down the line) or away from the target (face-on), so the backswing
        // itself tells us. This is the "orient by backswing direction" idea from published
        // fault-detection work.
        if directionOverride == nil, let a = ph.hands[ph.takeaway], let t = ph.hands[ph.top],
           abs(Double(t.x - a.x)) > 0.25 * L {
            var resolved = self
            resolved.directionOverride = t.x < a.x ? 1 : -1
            return resolved.analyze()
        }
        // Seen from the front the hands often finish the backswing hidden behind the head, back
        // above where they started, so the top alone says nothing. On the way there they still
        // swung out to one side: use the farthest they got. Without this, about one face-on
        // swing in twenty-five was measured by the Left-handed switch alone, and a left-hander
        // who had not set it was told they hung back when they had not.
        if directionOverride == nil, ph.takeaway < ph.top, let a = ph.hands[ph.takeaway] {
            let reach = ph.hands[ph.takeaway...ph.top].compactMap { $0 }.map { Double($0.x - a.x) }
            if let far = reach.max(by: { abs($0) < abs($1) }), abs(far) > 0.25 * L {
                var resolved = self
                resolved.directionOverride = far < 0 ? 1 : -1
                return resolved.analyze()
            }
        }
        m.detectedLeftHanded = lefty

        // Prefer the sound of the strike for impact, as long as it agrees roughly with the hands.
        if let heard = impactSoundTime, heard > ph.topTime, abs(heard - ph.impactTime) < 0.25 {
            ph.impactTime = heard
            if let index = track.index(nearest: heard), index > ph.top { ph.impact = index }
            m.impactSoundTime = heard
        }

        // Planted feet shouldn't move, so any apparent movement of the ankles is camera shake.
        let shiftTop = cameraShift(ph.takeaway, ph.top, torso: L)
        let shiftImpact = cameraShift(ph.takeaway, ph.impact, torso: L)

        m.addressTime = ph.takeawayTime
        m.topTime = ph.topTime
        m.impactTime = ph.impactTime

        let back = ph.topTime - ph.takeawayTime
        let down = ph.impactTime - ph.topTime
        m.backswingDuration = back
        m.downswingDuration = down
        if down > 0 { m.tempoRatio = back / down }
        if let arrive = ph.topArrive, let leave = ph.topLeave, arrive > ph.takeawayTime, leave < ph.impactTime {
            m.topPauseDuration = leave - arrive
        }

        if faceOn {
            faceOnMetrics(&m, ph, torso: L, shiftTop: shiftTop, shiftImpact: shiftImpact)
        } else {
            m.spineAngleAddress = spine(at: ph.takeaway)
            m.spineAngleTop = spine(at: ph.top)
            m.spineAngleImpact = spine(at: ph.impact)
            if let a = m.spineAngleAddress, let i = m.spineAngleImpact { m.postureChange = i - a }

            if let a = avg(hips, at: ph.takeaway), let i = avg(hips, at: ph.impact) {
                m.hipDriftPct = Double(i.x - a.x - shiftImpact.x) * ballDir / L * 100
                m.hipLiftPct = Double(a.y - (i.y - shiftImpact.y)) / L * 100
            }
            if let (a, t) = headPair(ph.takeaway, ph.top) {
                m.headMoveTopPct = dist(a, CGPoint(x: t.x - shiftTop.x, y: t.y - shiftTop.y)) / L * 100
            }
            if let (a, i) = headPair(ph.takeaway, ph.impact) {
                let steady = CGPoint(x: i.x - shiftImpact.x, y: i.y - shiftImpact.y)
                m.headMoveImpactPct = dist(a, steady) / L * 100
                m.headRisePct = Double(a.y - steady.y) / L * 100
            }
            m.trailKneeFlexAddress = kneeFlex(at: ph.takeaway)

            m.handPathShiftPct = handPathShift(ph, torso: L)
            if let line = planeLine, line.count == 2 {
                planeMetrics(&m, ph, line: line, torso: L)
            }
            clubMetrics(&m, ph)
        }

        // Planted feet do not travel. When they seem to, a long way and for more than a moment,
        // it is the picture that moved, and positions measured across that move mean nothing.
        if let moved = feetMove(from: ph.takeaway, to: ph.impact, torso: L) {
            m.feetMovePct = moved * 100
            m.sizeChangePct = sizeChange(from: ph.takeaway, to: ph.impact).map { $0 * 100 }
            if m.pictureMoved {
                m.hipDriftPct = nil
                m.hipLiftPct = nil
                m.headMoveTopPct = nil
                m.headMoveImpactPct = nil
                m.headRisePct = nil
                m.swayPct = nil
                m.hipShiftImpactPct = nil
                m.headSwayTopPct = nil
                m.headShiftImpactPct = nil
                m.handPathShiftPct = nil
                m.handsAbovePlaneImpactPct = nil
                m.handsVsShoulderPlaneTopPct = nil
            }
        }

        events(&m, ph)

        m.findings = findings(for: m)
        if directionOverride != nil, lefty != leftHanded {
            m.findings.append(Finding(title: "Measured as a \(lefty ? "left" : "right")-handed swing",
                                      detail: "The way you stand to the ball and take the club back shows which way you're facing, so the app used that. The Left-handed switch only matters when the app can't tell.",
                                      severity: .good))
        }
        return m
    }

    private func ankles(_ i: Int) -> CGPoint? { mid(p(i, .leftAnkle), p(i, .rightAnkle)) }

    /// The farthest the feet seem to get from where they were at address, on the way to impact,
    /// as a share of the torso. Only movement that lasts counts (`Reference.pictureMovedFor`):
    /// the least the feet were displaced over any such stretch, at its greatest.
    private func feetMove(from a: Int, to b: Int, torso L: Double) -> Double? {
        guard a < b, L > 0, let start = avg(ankles, at: a) else { return nil }
        return lasting((a...b).map { i in avg(ankles, at: i).map { dist($0, start) / L } }, from: a)
    }

    /// How much the shins, the thighs and the torso have all grown, or all shrunk, since
    /// address: the smallest of the three changes when they agree, nothing when they do not.
    /// A golfer moving changes them different ways; a picture zooming changes them all one way.
    private func sizeChange(from a: Int, to b: Int) -> Double? {
        func sizes(_ i: Int) -> [Double]? {
            guard let la = avg({ self.p($0, .leftAnkle) }, at: i), let ra = avg({ self.p($0, .rightAnkle) }, at: i),
                  let lk = avg({ self.p($0, .leftKnee) }, at: i), let rk = avg({ self.p($0, .rightKnee) }, at: i),
                  let lh = avg({ self.p($0, .leftHip) }, at: i), let rh = avg({ self.p($0, .rightHip) }, at: i),
                  let s = avg(shoulders, at: i), let h = avg(hips, at: i) else { return nil }
            return [(dist(la, lk) + dist(ra, rk)) / 2, (dist(lk, lh) + dist(rk, rh)) / 2, dist(s, h)]
        }
        guard a < b, let start = sizes(a), start.allSatisfy({ $0 > 0.005 }) else { return nil }
        let together: [Double?] = (a...b).map { i in
            guard let now = sizes(i) else { return nil }
            let changes = zip(now, start).map { $0 / $1 - 1 }
            guard changes.allSatisfy({ $0 > 0 }) || changes.allSatisfy({ $0 < 0 }) else { return 0 }
            return changes.map { abs($0) }.min()
        }
        return lasting(together, from: a)
    }

    /// The most a reading held for `Reference.pictureMovedFor`: the least it was over any such
    /// stretch of frames, at its greatest. `values[0]` belongs to frame `a`.
    private func lasting(_ values: [Double?], from a: Int) -> Double? {
        let frames = track.frames
        var most: Double? = nil
        for i in values.indices {
            guard var least = values[i] else { continue }
            var j = i
            while j + 1 < values.count, frames[a + j].t - frames[a + i].t < Reference.pictureMovedFor {
                j += 1
                if let d = values[j] { least = min(least, d) }
            }
            // A stretch cut short by impact is too short to count.
            guard frames[a + j].t - frames[a + i].t >= Reference.pictureMovedFor else { break }
            most = max(most ?? 0, least)
        }
        return most
    }

    /// How far the feet appear to move between two frames (camera shake). Ignored if large,
    /// which would mean the golfer really stepped.
    private func cameraShift(_ a: Int, _ b: Int, torso L: Double) -> CGPoint {
        guard let fa = avg(ankles, at: a), let fb = avg(ankles, at: b) else { return .zero }
        let d = CGPoint(x: fb.x - fa.x, y: fb.y - fa.y)
        return Double(hypot(d.x, d.y)) < 0.3 * L ? d : .zero
    }

    /// Extra checkpoints from the eight-position swing sequence: lead arm level with the ground
    /// going back and coming down (hands at shoulder height), and the finish.
    private func events(_ m: inout SwingMetrics, _ ph: Phases) {
        let frames = track.frames
        func armLevel(from lo: Int, to hi: Int, rising: Bool) -> Double? {
            guard lo < hi else { return nil }
            for k in lo..<hi {
                guard let h0 = ph.hands[k], let h1 = ph.hands[k + 1],
                      let s0 = shoulders(k), let s1 = shoulders(k + 1) else { continue }
                let d0 = Double(h0.y - s0.y)        // positive = hands below the shoulders
                let d1 = Double(h1.y - s1.y)
                if rising ? (d0 > 0 && d1 <= 0) : (d0 < 0 && d1 >= 0) {
                    let f = d0 == d1 ? 0 : d0 / (d0 - d1)
                    return frames[k].t + f * (frames[k + 1].t - frames[k].t)
                }
            }
            return nil
        }
        m.midBackswingTime = armLevel(from: ph.takeaway, to: ph.top, rising: true)
        m.midDownswingTime = armLevel(from: ph.top, to: ph.impact, rising: false)

        var best: Int?
        var bestY = CGFloat.infinity
        if ph.impact + 1 < frames.count {
            for k in (ph.impact + 1)..<frames.count {
                if let h = ph.hands[k], h.y < bestY { bestY = h.y; best = k }
            }
        }
        if let best { m.finishTime = frames[best].t }
    }

    // MARK: Hand path and plane

    /// How far the hands travel outside (+) or inside (-) their backswing path on the way down,
    /// averaged over the middle of the swing, as % of torso length.
    private func handPathShift(_ ph: Phases, torso L: Double) -> Double? {
        guard let a = ph.hands[ph.takeaway], let t = ph.hands[ph.top] else { return nil }

        func crossing(from lo: Int, to hi: Int, y: CGFloat) -> CGFloat? {
            guard lo < hi else { return nil }
            for k in lo..<hi {
                guard let p = ph.hands[k], let q = ph.hands[k + 1], p.y != q.y else { continue }
                if (p.y - y) * (q.y - y) <= 0 {
                    let f = (y - p.y) / (q.y - p.y)
                    return p.x + (q.x - p.x) * f
                }
            }
            return nil
        }

        var diffs: [Double] = []
        for f in [0.3, 0.4, 0.5, 0.6, 0.7] {
            let y = a.y + (t.y - a.y) * CGFloat(f)
            if let back = crossing(from: ph.takeaway, to: ph.top, y: y),
               let down = crossing(from: ph.top, to: ph.impact, y: y) {
                diffs.append(Double(down - back) * ballDir)
            }
        }
        guard diffs.count >= 3 else { return nil }
        return diffs.reduce(0, +) / Double(diffs.count) / L * 100
    }

    /// Signed distance of `p` above the line through `a` and `b` (positive = higher on screen).
    private func height(of p: CGPoint, aboveLineFrom a: CGPoint, to b: CGPoint) -> Double {
        var nx = Double(b.y - a.y)
        var ny = -Double(b.x - a.x)
        let len = max(1e-9, hypot(nx, ny))
        nx /= len
        ny /= len
        if ny > 0 { nx = -nx; ny = -ny }
        return Double(p.x - a.x) * nx + Double(p.y - a.y) * ny
    }

    private func planeMetrics(_ m: inout SwingMetrics, _ ph: Phases, line: [CGPoint], torso L: Double) {
        let a = CGPoint(x: line[0].x * track.aspect, y: line[0].y)
        let b = CGPoint(x: line[1].x * track.aspect, y: line[1].y)

        if let hands = ph.hands[ph.impact] {
            m.handsAbovePlaneImpactPct = height(of: hands, aboveLineFrom: a, to: b) / L * 100
        }
        // The "shoulder line" runs from the clubhead end of the shaft line through the shoulders at address.
        let clubhead = a.y > b.y ? a : b
        if let shoulders = avg(shoulders, at: ph.takeaway), let hands = ph.hands[ph.top] {
            m.handsVsShoulderPlaneTopPct = height(of: hands, aboveLineFrom: clubhead, to: shoulders) / L * 100
        }
    }

    // MARK: Feedback

    private func findings(for m: SwingMetrics) -> [Finding] {
        var out: [Finding] = []
        func f(_ v: Double, _ digits: Int = 0) -> String { String(format: "%.\(digits)f", v) }

        if m.pictureMoved, let moved = m.feetMovePct {
            out.append(Finding(title: "The picture moved during this swing",
                               detail: (m.sizeChangePct ?? 0) > Reference.pictureResized * 100
                                   ? "Every part of your body gets about \(f(m.sizeChangePct ?? 0))% bigger or smaller together before impact, which is the picture changing size, not you: a clip zoomed part-way, or a recording of the screen. Head, hip and hand positions can't be measured across that, so they are not shown. Tempo and the angles still are. Use the original video, not a recording of the screen."
                                   : "Your feet seem to shift about \(f(moved))% of your torso length before impact, which is the picture moving, not you: a camera that was knocked or that followed the swing. Head, hip and hand positions can't be measured across that, so they are not shown. Tempo and the angles still are. Film with the phone still.",
                               severity: .watch))
        }

        if let r = m.tempoRatio {
            // Tempo is never marked down against the professionals: studies find better golfers
            // quicker if anything, and what they share is repeating their own. The session
            // summary and the golfer's own usual are where tempo is judged.
            let own = "That range is a yardstick, not a target: repeating your own number from swing to swing matters more than matching theirs."
            let tour = "Tour players average about \(f(Reference.tempo.typical, 1)):1 and nearly all sit between \(f(Reference.tempo.watchBelow ?? 0, 1)) and \(f(Reference.tempo.watchAbove ?? 0, 1))."
            if Reference.tempo.severity(r) == .good {
                out.append(Finding(title: "Tempo \(f(r, 1)):1",
                                   detail: "Inside the range tour players swing at. \(tour) \(own)",
                                   severity: .good))
            } else if r < Reference.tempo.typical {
                out.append(Finding(title: "Tempo \(f(r, 1)):1 — quicker than tour players",
                                   detail: "Your backswing is short in time relative to your downswing. \(tour) Studies find better golfers quicker if anything, so this is not counted against you. \(own)",
                                   severity: .good))
            } else {
                out.append(Finding(title: "Tempo \(f(r, 1)):1 — slower than tour players",
                                   detail: "Your backswing takes a long time relative to your downswing. \(tour) \(own)",
                                   severity: .good))
            }
        }

        if m.tempoRatio != nil, !out.isEmpty, let note = m.tempoDescription {
            out[0].detail += " " + note
        }
        if m.tempoRatio != nil, !out.isEmpty, let note = m.topPauseDescription {
            out[0].detail += " " + note
        }

        if let a = m.spineAngleAddress {
            let hingeDrill = Advice.drill("Hip-hinge check: hold a club along your spine touching your head, upper back and tailbone. Bow from the hips, keeping all three contact points, until your arms hang freely under your shoulders, then take your grip.")
            let tour = "Tour players measure about \(f(Reference.spineAtAddress.watchBelow ?? 0))–\(f(Reference.spineAtAddress.watchAbove ?? 0))° here: less with a driver, more with a short iron."
            switch Reference.spineAtAddress.severity(a) {
            case .good:
                out.append(Finding(title: "Address posture \(f(a))°",
                                   detail: "Your forward bend is inside the range tour players set up in.",
                                   severity: .good))
            default:
                if a < Reference.spineAtAddress.typical {
                    out.append(Finding(title: "Upright at address (\(f(a))°)",
                                       detail: "Your torso is fairly upright. \(tour)",
                                       severity: .watch, drill: hingeDrill))
                } else {
                    out.append(Finding(title: "Bent over at address (\(f(a))°)",
                                       detail: "That's a lot of forward bend. \(tour)",
                                       severity: .watch, drill: hingeDrill))
                }
            }
        }

        if let d = m.postureChange {
            let postureDrill = Advice.drill("Slow-motion rehearsals: make five swings at quarter speed feeling your chest stay over the ball until after impact, then hit one ball at 60%. Check the Spine readout at impact against address.")
            switch Reference.postureChange.severity(d) {
            case .fault:
                out.append(Finding(title: "Standing up through impact (\(f(d))°)",
                                   detail: "Seen from behind the ball, the line from your hips to your shoulders is about \(f(-d))° more upright at impact than at address. Tour players come up about 3° and almost never more than 11°. Coaches commonly link this with the hips moving toward the ball and with uneven contact.",
                                   severity: .fault, drill: postureDrill))
            case .watch:
                out.append(Finding(title: "Slight loss of posture (\(f(d))°)",
                                   detail: "Seen from behind the ball, your upper body comes up more through impact than nearly all tour players' do. Keep an eye on it across several swings.",
                                   severity: .watch, drill: postureDrill))
            case .good:
                out.append(Finding(title: "Posture held through impact",
                                   detail: "Seen from behind the ball, your upper body at impact is as close to where it was at address as a tour player's. They come up a few degrees too.",
                                   severity: .good))
            }
        }

        if let h = m.hipDriftPct {
            let chairDrill = Advice.drill("Chair drill: set up with your backside just touching a chair back or your golf bag. Make slow swings keeping contact through impact — trail cheek going back, lead cheek replacing it coming down.")
            switch Reference.hipsTowardBall.severity(h) {
            case .fault:
                out.append(Finding(title: "Early extension",
                                   detail: "Your hips move toward the ball by about \(f(h))% of your torso length before impact, more than almost any tour player. Turn the guides on and watch your hips against the dashed vertical line.",
                                   severity: .fault, drill: chairDrill))
            case .watch:
                out.append(Finding(title: "Hips creeping toward the ball",
                                   detail: "About \(f(h))% of torso length by impact. Tour players are nearly always under \(f(Reference.hipsTowardBall.watchAbove ?? 0))%. Worth watching.",
                                   severity: .watch, drill: chairDrill))
            case .good:
                out.append(Finding(title: "Hips stay back",
                                   detail: "Your hips don't move toward the ball before impact any more than a tour player's do.",
                                   severity: .good))
            }
        }

        if let h = m.headMoveImpactPct {
            let headDrill = Advice.drill("Feet-together swings: hit short shots with your feet touching, which makes a big move off the ball hard to do. Then compare against the dashed circle.")
            let (severity, issue) = Reference.head(travel: h, rise: faceOn ? nil : m.headRisePct)
            switch issue {
            case .lifting:
                out.append(Finding(title: severity == .fault ? "Head lifting through impact" : "Head coming up a little",
                                   detail: "Your head is about \(f(m.headRisePct ?? 0))% of your torso length higher at impact than at address. Tour players' heads sink a little on the way down and almost never rise.",
                                   severity: severity,
                                   drill: Advice.drill("Hit half shots keeping your eyes on the spot where the ball was until you have counted \"one\" after contact.")))
            case .travelling:
                out.append(Finding(title: "Head travels further than tour players'",
                                   detail: "Your head travels about \(f(h))% of your torso length from address to impact. Tour players average about \(f(Reference.headTravel.typical))% and are nearly always under \(f(Reference.headTravel.watchAbove ?? 0))%. A moving head is not a fault in itself (theirs move too, mostly sinking), so watch this across several swings. Compare it with the dashed circle.",
                                   severity: severity, drill: headDrill))
            case .dropping:
                out.append(Finding(title: "Head sinking further than tour players'",
                                   detail: "Your head is about \(f(-(m.headRisePct ?? 0)))% of your torso length lower at impact than at address. Some sinking is normal (tour players average about 16%); this is more than nearly all of them. Coaches commonly link a big drop with hitting the ground first.",
                                   severity: severity, drill: headDrill))
            case .none:
                out.append(Finding(title: "Head moves like a tour player's",
                                   detail: "Your head travels no further from address to impact than a tour player's. Theirs move too: a little sinking on the way down is normal.",
                                   severity: .good))
            }
        }

        // Hands coming down outside the path they went back on: the "over the top" move.
        // Tour players' hands also come down a little outside, so only a big shift counts.
        if let shift = m.handPathShiftPct {
            if Reference.handPathOutside.severity(shift) != .good {
                out.append(Finding(title: "Hands coming down outside (over the top)",
                                   detail: "On the way down your hands travel about \(f(shift))% of your torso length farther from you than they did going back. Tour players average about \(f(Reference.handPathOutside.typical))% and are nearly always under \(f(Reference.handPathOutside.watchAbove ?? 0))%. Coaches commonly link hands thrown outward from the top with the club cutting across the ball (slices and pulls), though the hands' path is only a rough guide to the club's. One swing's reading can be off by 10, so look for it across several.",
                                   severity: .watch,
                                   drill: Advice.drill("Pump drill: from the top, rehearse the start of the downswing twice, letting the club head drop so it would reach the ball from your side of the target line, then swing through on the third.")))
            } else {
                out.append(Finding(title: "Hands come down on path",
                                   detail: "Your hands come down no farther outside their backswing path than a tour player's do.",
                                   severity: .good))
            }
        }

        // Face-on findings

        if let sway = m.swayPct {
            let swayDrill = Advice.drill("Stand your bag or an alignment stick just outside your trail hip. Make backswings turning inside it without bumping it.")
            switch Reference.sway.severity(sway) {
            case .fault:
                out.append(Finding(title: "Sway off the ball",
                                   detail: "Your hips slide away from the target by about \(f(sway))% of your torso length in the backswing instead of turning in place. Tour players average about \(f(Reference.sway.typical))%.",
                                   severity: .fault, drill: swayDrill))
            case .watch:
                out.append(Finding(title: "Some sway in the backswing",
                                   detail: "Your hips drift about \(f(sway))% of torso length away from the target going back. Tour players are nearly always under \(f(Reference.sway.watchAbove ?? 0))%.",
                                   severity: .watch, drill: swayDrill))
            case .good:
                out.append(Finding(title: "Centred backswing",
                                   detail: "Your hips turn without sliding away from the target any more than a tour player's do.",
                                   severity: .good))
            }
        }

        if let shift = m.hipShiftImpactPct {
            if Reference.hipShiftAtImpact.severity(shift) != .good {
                // The camera sees hips, not weight, and good players differ in how far they move
                // toward the target, so this is worded about the hips and is never a fault.
                out.append(Finding(title: "Hips behind their start at impact",
                                   detail: "Your hips are no closer to the target at impact than at address. Tour players have them about \(f(Reference.hipShiftAtImpact.typical))% of torso length toward the target. The camera sees your hips, not your weight, and good players differ in how far they move, so watch this across several swings.",
                                   severity: .watch,
                                   drill: Advice.drill("Step-through drill: hit half shots and let your trail foot step toward the target right after contact, like walking after the ball.")))
            } else {
                out.append(Finding(title: "Hips moving toward the target",
                                   detail: "Your hips are about \(f(shift))% of torso length closer to the target at impact than at address.",
                                   severity: .good))
            }
        }

        if let head = m.headShiftImpactPct, Reference.headTowardTarget.severity(head) != .good {
            out.append(Finding(title: "Head sliding toward the target",
                               detail: "Your head is about \(f(head))% of torso length ahead of where it started by impact. Tour players' heads usually stay behind where they started.",
                               severity: .watch,
                               drill: Advice.drill("Slow half swings feeling your lead ear stay behind the ball until after contact.")))
        }

        // The lead arm at the top is measured but not judged: from one camera a straight arm
        // pointing toward or away from the lens reads as bent, and tour players average 129°.

        // Club tracking finding (down the line only, and only when the tracking held up)

        // Shown, not judged: there is no professional range for it (`Reference.clubSteepening`).
        if let steep = m.shaftSteepeningDeg {
            if steep > 3 {
                out.append(Finding(title: "Club steeper coming down (experimental)",
                                   detail: "With your hands at the same height, the shaft reads about \(f(steep))° more upright on the downswing than on the backswing. This is shown, not judged: the club tracking is experimental and there is no tour range for this number yet. Turn on Club and check the yellow line sits on the shaft.",
                                   severity: .good))
            } else if steep < -3 {
                out.append(Finding(title: "Club shallows coming down (experimental)",
                                   detail: "The shaft is about \(f(-steep))° flatter on the downswing than on the backswing at the same hand height.",
                                   severity: .good))
            } else {
                out.append(Finding(title: "Club returns on a similar plane (experimental)",
                                   detail: "The shaft angle on the way down is within a few degrees of the backswing at the same hand height.",
                                   severity: .good))
            }
        }

        return out
    }

    // MARK: Face-on measurements

    /// +1 when the target is to the right on screen (right-hander filmed face-on).
    private var targetDir: Double { ballDir }

    private func jointAngle(_ a: CGPoint, _ vertex: CGPoint, _ c: CGPoint) -> Double {
        let v1 = CGPoint(x: a.x - vertex.x, y: a.y - vertex.y)
        let v2 = CGPoint(x: c.x - vertex.x, y: c.y - vertex.y)
        let cosv = Double(v1.x * v2.x + v1.y * v2.y) / max(1e-9, Double(hypot(v1.x, v1.y) * hypot(v2.x, v2.y)))
        return acos(max(-1, min(1, cosv))) * 180 / .pi
    }

    private func faceOnMetrics(_ m: inout SwingMetrics, _ ph: Phases, torso L: Double,
                               shiftTop: CGPoint, shiftImpact: CGPoint) {
        if let a = avg(hips, at: ph.takeaway), let t = avg(hips, at: ph.top) {
            m.swayPct = -Double(t.x - a.x - shiftTop.x) * targetDir / L * 100
        }
        if let a = avg(hips, at: ph.takeaway), let i = avg(hips, at: ph.impact) {
            m.hipShiftImpactPct = Double(i.x - a.x - shiftImpact.x) * targetDir / L * 100
            m.hipLiftPct = Double(a.y - (i.y - shiftImpact.y)) / L * 100
        }
        if let (a, t) = headPair(ph.takeaway, ph.top) {
            let steady = CGPoint(x: t.x - shiftTop.x, y: t.y - shiftTop.y)
            m.headSwayTopPct = -Double(steady.x - a.x) * targetDir / L * 100
            m.headMoveTopPct = dist(a, steady) / L * 100
        }
        if let (a, i) = headPair(ph.takeaway, ph.impact) {
            let steady = CGPoint(x: i.x - shiftImpact.x, y: i.y - shiftImpact.y)
            m.headShiftImpactPct = Double(steady.x - a.x) * targetDir / L * 100
            m.headMoveImpactPct = dist(a, steady) / L * 100
            m.headRisePct = Double(a.y - steady.y) / L * 100
        }
        if let s = avg(shoulders, at: ph.impact), let h = avg(hips, at: ph.impact) {
            m.sideTiltImpact = atan2(-Double(s.x - h.x) * targetDir, Double(h.y - s.y)) * 180 / .pi
        }

        let lead: (Joint, Joint, Joint) = lefty
            ? (.rightShoulder, .rightElbow, .rightWrist)
            : (.leftShoulder, .leftElbow, .leftWrist)
        if let s = avg({ self.p($0, lead.0) }, at: ph.top),
           let e = avg({ self.p($0, lead.1) }, at: ph.top),
           let w = avg({ self.p($0, lead.2) }, at: ph.top) {
            m.leadArmAngleTop = jointAngle(s, e, w)
        }

        if let la = avg({ self.p($0, .leftAnkle) }, at: ph.takeaway),
           let ra = avg({ self.p($0, .rightAnkle) }, at: ph.takeaway),
           let ls = avg({ self.p($0, .leftShoulder) }, at: ph.takeaway),
           let rs = avg({ self.p($0, .rightShoulder) }, at: ph.takeaway) {
            let shoulderWidth = dist(ls, rs)
            if shoulderWidth > 0.01 { m.stanceWidthRatio = dist(la, ra) / shoulderWidth }
        }
    }

    // MARK: Club measurements (experimental)

    /// Compares how upright the shaft is going back and coming down, with the hands at the same height.
    private func clubMetrics(_ m: inout SwingMetrics, _ ph: Phases) {
        guard let club else { return }
        let frames = track.frames
        let start = frames[ph.takeaway].t
        let end = frames[ph.impact].t
        let inSwing = club.frames.filter { $0.t >= start && $0.t <= end }
        guard inSwing.count >= 8 else { return }
        let quality = Double(inSwing.filter { $0.conf >= 0.3 }.count) / Double(inSwing.count)
        m.clubTrackQuality = quality
        guard quality >= 0.5, let a = ph.hands[ph.takeaway], let t = ph.hands[ph.top] else { return }

        let level = a.y + (t.y - a.y) * 0.55
        func crossingTime(from lo: Int, to hi: Int) -> Double? {
            guard lo < hi else { return nil }
            for k in lo..<hi {
                guard let p = ph.hands[k], let q = ph.hands[k + 1] else { continue }
                if (p.y - level) * (q.y - level) <= 0 { return frames[k].t }
            }
            return nil
        }
        func steepness(near time: Double) -> Double? {
            let window = (end - start) * 0.06
            let close = inSwing.filter { $0.conf >= 0.3 && abs($0.t - time) <= window }
                .sorted { abs($0.t - time) < abs($1.t - time) }
                .prefix(3)
            guard !close.isEmpty else { return nil }
            let values = close.map { asin(abs(sin($0.angle * .pi / 180))) * 180 / .pi }
            return values.reduce(0, +) / Double(values.count)
        }
        guard let backTime = crossingTime(from: ph.takeaway, to: ph.top),
              let downTime = crossingTime(from: ph.top, to: ph.impact),
              let back = steepness(near: backTime),
              let down = steepness(near: downTime) else { return }
        m.shaftSteepeningDeg = down - back
    }
}
