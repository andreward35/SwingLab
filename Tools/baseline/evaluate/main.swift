import Foundation

// Runs the app's real swing analysis (SwingAnalyzer.swift) over saved body-tracking files from the
// reference clips and writes one line of measurements per swing. Pure maths: no video, no Vision.
// usage: evaluate <poses folder> <labels.tsv> <output.jsonl>

let args = CommandLine.arguments
guard args.count >= 4 else {
    print("usage: evaluate <poses folder> <labels.tsv> <output.jsonl>")
    exit(2)
}

struct Label {
    var view: String
    var slow: Bool
    var club: String
    var sex: String
    var player: String
    var events: [Int]
}
var labels: [Int: Label] = [:]
for line in try String(contentsOfFile: args[2], encoding: .utf8).split(separator: "\n").dropFirst() {
    let cells = line.split(separator: "\t").map(String.init)
    guard cells.count >= 7, let id = Int(cells[0]) else { continue }
    labels[id] = Label(view: cells[1], slow: cells[2] == "1", club: cells[3], sex: cells[4], player: cells[5],
                       events: cells[6].split(separator: ",").compactMap { Int($0) })
}

struct Dump: Decodable {
    var id: Int
    var fps: Double
    var frames: Int
    var aspect: Double
    var t: [Int]
    var p: [[Int]]
    // Newer tracking also keeps everybody else in the picture (see posedump), so the app's way
    // of choosing the golfer is measured here too.
    var ct: [Int]?
    var o: [[[Int]]]?
}

func unpack(_ row: [Int]) -> [String: JointPoint] {
    var joints: [String: JointPoint] = [:]
    guard row.count == Joint.allCases.count * 3 else { return joints }
    for (k, joint) in Joint.allCases.enumerated() where row[k * 3 + 2] > 0 {
        joints[joint.rawValue] = JointPoint(x: Double(row[k * 3]) / 10000, y: Double(row[k * 3 + 1]) / 10000,
                                            c: Double(row[k * 3 + 2]) / 100)
    }
    return joints
}

/// One person's joints over a clip (nil where nobody was followed), readable at any moment by
/// blending the pictures either side. Lets a clip be replayed slower, or looked at less often.
struct Followed {
    var t: [Double]
    var joints: [[String: JointPoint]?]
    var step: Double                // seconds between the clip's pictures

    func at(_ x: Double) -> [String: JointPoint]? {
        guard !t.isEmpty, x >= t[0] - step / 2, x <= t[t.count - 1] + step / 2 else { return nil }
        var lo = 0, hi = t.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if t[mid] <= x { lo = mid } else { hi = mid }
        }
        if x <= t[lo] { return joints[lo] }
        if x >= t[hi] { return joints[hi] }
        let w = (x - t[lo]) / (t[hi] - t[lo])
        guard t[hi] - t[lo] <= step * 2.5, let a = joints[lo], let b = joints[hi] else {
            return w < 0.5 ? joints[lo] : joints[hi]
        }
        var out: [String: JointPoint] = [:]
        for (name, p) in a {
            if let q = b[name] {
                out[name] = JointPoint(x: p.x + (q.x - p.x) * w, y: p.y + (q.y - p.y) * w, c: min(p.c, q.c))
            } else if w < 0.5 {
                out[name] = p
            }
        }
        for (name, q) in b where a[name] == nil && w >= 0.5 { out[name] = q }
        return out
    }

    /// The swings range mode would see if everything took `slower` times as long and the phone
    /// looked `looks` times a second. Times are in the slowed clip's seconds.
    func swings(slower: Double, looks: Double, changes: [Double]) -> [[Double]] {
        var spotter = SwingSpotter()
        var found: [[Double]] = []
        var x = 0.0, next = 0
        let end = (t.last ?? 0) * slower
        while x <= end {
            while next < changes.count, changes[next] * slower <= x {
                if !spotter.sawImpact { spotter.reset() }
                next += 1
            }
            let seen = spotter.sawImpact
            _ = spotter.step(SwingSpotter.reading(at(x / slower)), t: x)
            if !seen, case .hit(let swing) = spotter.phase { found.append([swing.firstHigh, swing.impact]) }
            x += 1 / looks
        }
        return found
    }
}

/// Bends a tracked swing by a known amount, to see whether the analysis notices: every reference
/// swing is a good one, so this is the nearest thing to a fault that can be tested without
/// amateur video. Sizes are in % of torso length, or degrees for standing up.
struct Bender {
    var frames: [PoseFrame]
    var aspect: Double
    var torso: Double           // shoulders to hips, in picture heights
    var toward: Double          // +1 when the ball (down the line) or the target (face-on) is to the right
    var address: Double, top: Double, impact: Double    // the hand-marked moments, seconds

    static let pelvis: [Joint] = [.leftHip, .rightHip, .root]
    static let knees: [Joint] = [.leftKnee, .rightKnee]
    static let chest: [Joint] = [.leftShoulder, .rightShoulder, .neck, .nose]
    static let elbows: [Joint] = [.leftElbow, .rightElbow]

    private func eased(_ u: Double) -> Double {
        let x = max(0, min(1, u))
        return x * x * (3 - 2 * x)
    }

    private func slide(_ frame: inout PoseFrame, _ names: [Joint], by percent: Double) {
        for name in names {
            guard var p = frame.joints[name.rawValue] else { continue }
            p.x += percent / 100 * torso * toward / aspect
            frame.joints[name.rawValue] = p
        }
    }

    func bent(_ fault: String, by size: Double) -> [PoseFrame] {
        frames.map { original in
            var frame = original
            let down = eased((frame.t - top) / (impact - top))                  // 0 at the top, 1 from impact on
            let back = frame.t <= top ? eased((frame.t - address) / (top - address)) : 1 - down     // 1 at the top only
            switch fault {
            case "hipsToBall":      // early extension: the pelvis moves toward the ball coming down
                slide(&frame, Self.pelvis, by: size * down)
                slide(&frame, Self.knees, by: size * down / 2)
            case "standUp":         // chest and head turn upright about the hips coming down
                let hips = [Joint.leftHip, .rightHip].compactMap { frame.joints[$0.rawValue] }
                guard !hips.isEmpty else { break }
                let hx = hips.map { $0.x }.reduce(0, +) / Double(hips.count) * aspect
                let hy = hips.map { $0.y }.reduce(0, +) / Double(hips.count)
                let angle = -size * down * toward * .pi / 180
                for (names, share) in [(Self.chest, 1.0), (Self.elbows, 0.5)] {
                    for name in names {
                        guard let p = frame.joints[name.rawValue] else { continue }
                        let x = p.x * aspect - hx, y = p.y - hy
                        let nx = x * cos(angle) - y * sin(angle), ny = x * sin(angle) + y * cos(angle)
                        frame.joints[name.rawValue] = JointPoint(x: (hx + x + (nx - x) * share) / aspect,
                                                                 y: hy + y + (ny - y) * share, c: p.c)
                    }
                }
            case "sway":            // face-on: the pelvis slides away from the target going back
                slide(&frame, Self.pelvis, by: -size * back)
                slide(&frame, Self.knees, by: -size * back / 2)
            case "hangBack":        // face-on: the pelvis is left behind at impact
                slide(&frame, Self.pelvis, by: -size * down)
                slide(&frame, Self.knees, by: -size * down / 2)
            case "handsOut":        // the hands thrown outward, toward the ball, on the way down
                let within = frame.t > top && frame.t < impact ? sin(.pi * (frame.t - top) / (impact - top)) : 0
                slide(&frame, [.leftWrist, .rightWrist], by: size * within)
                slide(&frame, Self.elbows, by: size * within / 2)
            default:
                break
            }
            return frame
        }
    }
}

/// The same picture seen in a mirror: a right-hander becomes a left-hander, with nothing else
/// about the swing changed.
func mirrored(_ joints: [String: JointPoint]) -> [String: JointPoint] {
    var out: [String: JointPoint] = [:]
    for (name, p) in joints {
        let other = name.hasPrefix("left") ? "right" + name.dropFirst(4)
            : name.hasPrefix("right") ? "left" + name.dropFirst(5) : name
        out[other] = JointPoint(x: 1 - p.x, y: p.y, c: p.c)
    }
    return out
}

/// Every number and yes/no in a set of measurements, by name, so two sets can be compared.
func numbers(_ m: SwingMetrics) -> [String: Double] {
    guard let data = try? JSONEncoder().encode(m),
          let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    var out: [String: Double] = [:]
    for (name, value) in fields {
        if let n = value as? NSNumber { out[name] = n.doubleValue }
    }
    return out
}

/// The scorecard lines that are not "good", as area:severity.
func remarks(_ m: SwingMetrics) -> [String] {
    FocusArea.measured.compactMap { area in
        area.row(m).flatMap { $0.severity == .good ? nil : "\(area.rawValue):\($0.severity)" }
    }
}

/// How many swings range mode would notice in a clip, fed as the camera feeds it.
func swingsSpotted(_ crowd: [CrowdFrame], aspect: Double) -> Int {
    var watcher = LiveFollower(), spotter = SwingSpotter()
    var lastLook = -Double.infinity
    var swings = 0
    for frame in crowd where frame.t - lastLook >= 1.0 / 20.0 {
        lastLook = frame.t
        let before = watcher.changes
        let joints = watcher.follow(frame.bodies, t: frame.t, aspect: aspect, midSwing: spotter.midSwing)
        if watcher.changes != before, !spotter.sawImpact { spotter.reset() }
        let seen = spotter.sawImpact
        _ = spotter.step(SwingSpotter.reading(joints), t: frame.t)
        if !seen, case .hit = spotter.phase { swings += 1 }
    }
    return swings
}

/// A left-handed copy of the clip, measured three ways.
struct Mirror: Encodable {
    var numbers: [String: Double]       // with the Left-handed switch on, as a left-hander would have it
    var remarks: [String]
    var unset: [String: Double]         // with the switch left off
    var unsetRemarks: [String]
    var spotted: Int?
    var bent: [String: [Double]]?
}

struct Row: Encodable {
    var id: Int
    var view: String
    var slow: Bool
    var club: String
    var sex: String
    var player: String
    var fps: Double
    var frames: Int             // frames in the clip
    var tracked: Int            // frames where a body was found
    var wrists: Int             // frames where at least one wrist was found
    var labelTimes: [Double]    // the eight hand-labelled moments, in seconds
    var liveKept: Double?       // share of the golfer's frames in which the live camera's follower was on them
    var spotted: [[Double]]?    // swings range mode would have seen: [hands first up, hands back down] in seconds
    var spottedSlower: [[Double]]?  // the same if the swing took half as long again (times in the slowed clip)
    var spottedSparse: [[Double]]?  // the same if the phone only looked ten times a second
    var bent: [String: [Double]]?   // a fault added on purpose: [its size, what the app read after, what it read before]
    var remarks: [String]           // scorecard lines that are not "good"
    var mirror: Mirror?             // the same clip as its mirror image: a left-handed copy
    /// The swing drawn as one line (SwingTrace): points going back, coming down and through; whether
    /// the hip line stands behind the backside (1 yes, 0 the wrong side, -1 none drawn); whether the
    /// head box is round the nose; the most the mirror image's line differs once flipped back; and,
    /// down the line, the plane line: how steep it is (degrees up from the ground, -1 if none) and
    /// how far out from the hands the ball was put, in torso lengths.
    var trace: [Double]?
    /// Down the line, the shoulders as the camera sees them at address and at impact, in torso
    /// lengths: how far the trail shoulder is below the lead one (address, impact) and how far it
    /// is toward the ball from it (address, impact). Side bend and turn together put the trail
    /// shoulder lower and nearer the ball; one camera cannot tell the two apart.
    var shoulders: [Double]?
    var metrics: SwingMetrics
}

/// One professional's clips from one camera angle, treated as a practice session.
struct SessionRow: Encodable {
    var player: String
    var view: String
    var swings: Int
    var fault: String?          // the area the summary would lead with as a repeating fault
    var tendencies: [String]    // areas the summary would call a tendency (the tighter session limits)
    var ownRhythm: Bool         // tempo outside the professionals' range but steady: shown, not led with
}

/// A clip kept for the session run-through: what it measured, and the means to add a fault.
struct Clip {
    var metrics: SwingMetrics
    var bender: Bender?
    var aspect: Double
    var faceOn: Bool

    func with(_ fault: String, _ size: Double) -> SwingMetrics {
        guard let bender, size != 0 else { return metrics }
        return SwingAnalyzer(track: PoseTrack(aspect: aspect, frames: bender.bent(fault, by: size)),
                             leftHanded: false, faceOn: faceOn).analyze()
    }
}
var clips: [String: [Clip]] = [:]

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
var out = ""
var byPlayer: [String: [SwingMetrics]] = [:]
var count = 0, found = 0
let files = try FileManager.default.contentsOfDirectory(atPath: args[1]).filter { $0.hasSuffix(".json") }
for name in files.sorted(by: { (Int($0.dropLast(5)) ?? 0) < (Int($1.dropLast(5)) ?? 0) }) {
    guard let data = FileManager.default.contents(atPath: args[1] + "/" + name),
          let dump = try? JSONDecoder().decode(Dump.self, from: data),
          let label = labels[dump.id], dump.fps > 0 else { continue }
    var frames: [PoseFrame] = []
    var liveKept: Double?
    var spotted: [[Double]]?
    var spottedSlower: [[Double]]?
    var spottedSparse: [[Double]]?
    var mirrorCrowd: [CrowdFrame]?
    if let times = dump.ct, let others = dump.o, times.count == others.count {
        var chosen: [Int: [Int]] = [:]
        for (i, row) in dump.p.enumerated() where i < dump.t.count { chosen[dump.t[i]] = row }
        let crowd = times.enumerated().map { i, stamp in
            CrowdFrame(t: Double(stamp) / 100000,
                       bodies: ((chosen[stamp].map { [$0] } ?? []) + others[i]).map(unpack).filter { !$0.isEmpty })
        }
        frames = PersonPicker.pick(crowd, aspect: dump.aspect)
        mirrorCrowd = crowd.map { CrowdFrame(t: $0.t, bodies: $0.bodies.map(mirrored)) }
        // Range mode can't wait for the whole clip: it follows one person as the pictures arrive
        // (LiveFollower). Count how often that is the person the whole-clip choice settles on.
        var golferAt: [Double: [String: JointPoint]] = [:]
        for frame in frames { golferAt[frame.t] = frame.joints }
        var follower = LiveFollower()
        var kept = 0
        for frame in crowd {
            let watched = follower.follow(frame.bodies, t: frame.t, aspect: dump.aspect)
            guard let golfer = golferAt[frame.t], let watched, watched.count == golfer.count else { continue }
            if golfer.allSatisfy({ name, p in watched[name].map { $0.x == p.x && $0.y == p.y } ?? false }) { kept += 1 }
        }
        if !frames.isEmpty { liveKept = Double(kept) / Double(frames.count) }
        // And range mode's way of noticing a swing (SwingSpotter), fed as the camera feeds it:
        // one person followed, at most twenty pictures a second.
        var watcher = LiveFollower(), spotter = SwingSpotter()
        var lastLook = -Double.infinity
        var swings: [[Double]] = []
        for frame in crowd where frame.t - lastLook >= 1.0 / 20.0 {
            lastLook = frame.t
            let before = watcher.changes
            let joints = watcher.follow(frame.bodies, t: frame.t, aspect: dump.aspect, midSwing: spotter.midSwing)
            if watcher.changes != before, !spotter.sawImpact { spotter.reset() }
            let seen = spotter.sawImpact
            _ = spotter.step(SwingSpotter.reading(joints), t: frame.t)
            // Counted when the hands come down and go up again, not 1.2 s later when the app
            // would cut the clip: many reference clips end before that.
            if !seen, case .hit(let swing) = spotter.phase { swings.append([swing.firstHigh, swing.impact]) }
        }
        spotted = swings
        // Every reference swing is a professional's, and quick. An amateur's takes longer, and a
        // busy phone looks less often than twenty times a second. So replay what the live camera
        // followed two more ways: half as long again, and at ten looks a second.
        if !label.slow {
            var live = LiveFollower(), guide = SwingSpotter()
            var joints: [[String: JointPoint]?] = []
            var changes: [Double] = []
            for frame in crowd {
                let before = live.changes
                let watched = live.follow(frame.bodies, t: frame.t, aspect: dump.aspect, midSwing: guide.midSwing)
                if live.changes != before {
                    changes.append(frame.t)
                    if !guide.sawImpact { guide.reset() }
                }
                _ = guide.step(SwingSpotter.reading(watched), t: frame.t)
                joints.append(watched)
            }
            let followed = Followed(t: crowd.map { $0.t }, joints: joints, step: 1 / dump.fps)
            spottedSlower = followed.swings(slower: 1.5, looks: 20, changes: changes)
            spottedSparse = followed.swings(slower: 1, looks: 10, changes: changes)
        }
    } else {
        for (i, row) in dump.p.enumerated() where i < dump.t.count && row.count == Joint.allCases.count * 3 {
            frames.append(PoseFrame(t: Double(dump.t[i]) / 100000, joints: unpack(row)))
        }
    }
    let wrists = frames.filter { $0.point(.leftWrist) != nil || $0.point(.rightWrist) != nil }.count
    let track = PoseTrack(aspect: dump.aspect, frames: frames)
    let metrics = SwingAnalyzer(track: track, leftHanded: false, faceOn: label.view == "face-on").analyze()
    // A known fault added to the same swing: does the reading move by that much?
    let moments = label.events.map { Double($0) / dump.fps }
    let faceOn = label.view == "face-on"
    func bender(_ frames: [PoseFrame], _ metrics: SwingMetrics) -> Bender? {
        let lengths = frames.compactMap { frame -> Double? in
            // Both sides where both are seen, so a mirror image gets a fault of exactly the same size.
            func middle(_ a: Joint, _ b: Joint) -> (x: Double, y: Double)? {
                let seen = [a, b].compactMap { frame.point($0) }
                guard !seen.isEmpty else { return nil }
                return (seen.map { Double($0.x) }.reduce(0, +) / Double(seen.count), seen.map { Double($0.y) }.reduce(0, +) / Double(seen.count))
            }
            guard let s = middle(.leftShoulder, .rightShoulder), let h = middle(.leftHip, .rightHip) else { return nil }
            return hypot((s.x - h.x) * dump.aspect, s.y - h.y)
        }.sorted()
        guard metrics.tempoRatio != nil, let lefty = metrics.detectedLeftHanded, moments.count >= 6, moments[5] > moments[3], moments[3] > moments[0], !lengths.isEmpty else { return nil }
        return Bender(frames: frames, aspect: dump.aspect, torso: lengths[lengths.count / 2], toward: lefty ? -1 : 1,
                      address: moments[0], top: moments[3], impact: moments[5])
    }
    func bend(_ frames: [PoseFrame], _ metrics: SwingMetrics, leftHanded: Bool) -> [String: [Double]] {
        var bent: [String: [Double]] = [:]
        guard let bender = bender(frames, metrics) else { return bent }
        let trials: [(String, Double, (SwingMetrics) -> Double?)] = faceOn
            ? [("sway", 25, { $0.swayPct }), ("hangBack", 30, { $0.hipShiftImpactPct })]
            : [("hipsToBall", 25, { $0.hipDriftPct }), ("standUp", 20, { $0.postureChange })]
        for (fault, size, reading) in trials {
            let after = SwingAnalyzer(track: PoseTrack(aspect: dump.aspect, frames: bender.bent(fault, by: size)),
                                      leftHanded: leftHanded, faceOn: faceOn).analyze()
            if let was = reading(metrics), let now = reading(after) { bent[fault] = [size, now, was] }
        }
        return bent
    }
    let bent = bend(frames, metrics, leftHanded: false)
    // The owner is left-handed and nearly every reference swing is a right-hander's. So measure
    // each clip again as its mirror image, which is the same swing made left-handed: everything
    // must come out the same, except that it reads as left-handed.
    let leftFrames = mirrorCrowd.map { PersonPicker.pick($0, aspect: dump.aspect) } ?? frames.map { PoseFrame(t: $0.t, joints: mirrored($0.joints)) }
    let leftTrack = PoseTrack(aspect: dump.aspect, frames: leftFrames)
    let left = SwingAnalyzer(track: leftTrack, leftHanded: true, faceOn: faceOn).analyze()
    let leftUnset = SwingAnalyzer(track: leftTrack, leftHanded: false, faceOn: faceOn).analyze()
    let leftBent = bend(leftFrames, left, leftHanded: true)
    let mirror = Mirror(numbers: numbers(left), remarks: remarks(left), unset: numbers(leftUnset), unsetRemarks: remarks(leftUnset),
                        spotted: mirrorCrowd.map { swingsSpotted($0, aspect: dump.aspect) }, bent: leftBent.isEmpty ? nil : leftBent)
    var drawn: [Double]?
    if let trace = SwingTrace.make(track: track, metrics: metrics, faceOn: faceOn, clubName: label.club),
       let frame = track.frame(nearest: metrics.addressTime ?? 0) {
        var hipSide = -1.0
        if let line = trace.hipLine, let l = frame.point(.leftHip), let r = frame.point(.rightHip),
           let lw = frame.point(.leftWrist) ?? frame.point(.rightWrist) {
            let hipX = Double(l.x + r.x) / 2
            let handX = Double(frame.point(.rightWrist).map { ($0.x + lw.x) / 2 } ?? lw.x)
            // Down the line the hands hang on the ball's side of the hips, and the line belongs on the other.
            hipSide = faceOn ? 1 : ((line.x1 - hipX) * (handX - hipX) < 0 ? 1 : 0)
        }
        var boxed = 0.0
        if let box = trace.headBox, let nose = frame.point(.nose) ?? frame.point(.neck) {
            boxed = box.contains(x: Double(nose.x), y: Double(nose.y)) ? 1 : 0
        }
        var apart = 1.0
        if let other = SwingTrace.make(track: leftTrack, metrics: left, faceOn: faceOn, clubName: label.club) {
            let mine = trace.back + trace.down + trace.through
            let theirs = other.back + other.down + other.through
            if mine.count == theirs.count {
                apart = 0
                for i in mine.indices {
                    apart = max(apart, abs(mine[i].x - (1 - theirs[i].x)), abs(mine[i].y - theirs[i].y))
                }
                if let a = trace.hipLine, let b = other.hipLine { apart = max(apart, abs(a.x1 - (1 - b.x1))) }
                if (trace.hipLine == nil) != (other.hipLine == nil) { apart = 1 }
                if let a = trace.plane, let b = other.plane {
                    apart = max(apart, abs(a.ball.x - (1 - b.ball.x)), abs(a.line.x2 - (1 - b.line.x2)), abs(a.line.y2 - b.line.y2))
                }
                if (trace.plane == nil) != (other.plane == nil) { apart = 1 }
            }
        }
        var steep = -1.0, reach = 0.0
        if let plane = trace.plane, let s = trace.spineLine,
           let hands = frame.point(.leftWrist) ?? frame.point(.rightWrist) {
            let across = abs(plane.line.x2 - plane.line.x1) * track.aspect
            steep = atan2(plane.line.y1 - plane.line.y2, across) * 180 / .pi
            // The spine line runs 1.35 torso lengths, hips to beyond the shoulders.
            let dx = (s.x2 - s.x1) * track.aspect, dy = s.y2 - s.y1
            let torso = (dx * dx + dy * dy).squareRoot() / 1.35
            let handX = Double(frame.point(.rightWrist).map { ($0.x + hands.x) / 2 } ?? hands.x)
            if torso > 0 { reach = abs(plane.ball.x - handX) * track.aspect / torso }
        }
        drawn = [Double(trace.back.count), Double(trace.down.count), Double(trace.through.count), hipSide, boxed, apart, steep, reach]
    }
    var shoulderLine: [Double]?
    if !faceOn, let t0 = metrics.addressTime, let t1 = metrics.impactTime,
       let i0 = track.index(nearest: t0), let i1 = track.index(nearest: t1) {
        let lefty = metrics.detectedLeftHanded ?? false
        let trail: Joint = lefty ? .leftShoulder : .rightShoulder
        let lead: Joint = lefty ? .rightShoulder : .leftShoulder
        let ballSide: Double = lefty ? -1 : 1
        func middle(_ joint: Joint, _ at: Int) -> (x: Double, y: Double)? {
            var xs: [Double] = [], ys: [Double] = []
            for k in max(0, at - 2)...min(track.frames.count - 1, at + 2) {
                if let q = track.frames[k].point(joint) { xs.append(Double(q.x)); ys.append(Double(q.y)) }
            }
            guard xs.count >= 2 else { return nil }
            return (xs.reduce(0, +) / Double(xs.count), ys.reduce(0, +) / Double(ys.count))
        }
        if let ta = middle(trail, i0), let la = middle(lead, i0), let ti = middle(trail, i1), let li = middle(lead, i1),
           let ha = middle(.leftHip, i0), let hb = middle(.rightHip, i0) {
            let sx = (ta.x + la.x) / 2 - (ha.x + hb.x) / 2, sy = (ta.y + la.y) / 2 - (ha.y + hb.y) / 2
            let torso = ((sx * track.aspect) * (sx * track.aspect) + sy * sy).squareRoot()
            if torso > 0 {
                shoulderLine = [(ta.y - la.y) / torso, (ti.y - li.y) / torso,
                                (ta.x - la.x) * ballSide * track.aspect / torso, (ti.x - li.x) * ballSide * track.aspect / torso]
            }
        }
    }
    let row = Row(id: dump.id, view: label.view, slow: label.slow, club: label.club, sex: label.sex, player: label.player,
                  fps: dump.fps, frames: dump.frames, tracked: frames.count, wrists: wrists,
                  labelTimes: label.events.map { Double($0) / dump.fps }, liveKept: liveKept, spotted: spotted, spottedSlower: spottedSlower, spottedSparse: spottedSparse,
                  bent: bent.isEmpty ? nil : bent, remarks: remarks(metrics), mirror: mirror, trace: drawn, shoulders: shoulderLine, metrics: metrics)
    if let line = try? encoder.encode(row), let text = String(data: line, encoding: .utf8) {
        out += text + "\n"
    }
    count += 1
    if metrics.tempoRatio != nil {
        found += 1
        let key = label.player.trimmingCharacters(in: .whitespaces) + "\t" + label.view
        byPlayer[key, default: []].append(metrics)
        clips[key, default: []].append(Clip(metrics: metrics, bender: bender(frames, metrics), aspect: dump.aspect, faceOn: faceOn))
    }
}
try out.write(toFile: args[3], atomically: true, encoding: .utf8)

// The session summary holds a session's middle swing to tighter limits than one swing. Run it on
// each professional's own clips, as the nearest thing to a professional's practice session, to
// see how often a good player would be told about a tendency.
var sessions = ""
for (key, swings) in byPlayer.sorted(by: { $0.key < $1.key }) where swings.count >= Reference.sessionSwingsNeeded {
    let parts = key.components(separatedBy: "\t")
    let summary = SessionSummary.make(swings: swings)
    let row = SessionRow(player: parts[0], view: parts[1], swings: swings.count, fault: summary.mainFault?.area.rawValue,
                         tendencies: summary.lines.filter { $0.tendency != nil }.map { $0.area.rawValue },
                         ownRhythm: summary.lines.contains { $0.ownRhythm })
    if let line = try? encoder.encode(row), let text = String(data: line, encoding: .utf8) { sessions += text + "\n" }
}
try sessions.write(toFile: args[3] + ".sessions", atomically: true, encoding: .utf8)

// What a session sounds like. Range mode decides what to show and say in SessionScript, so
// replaying clips through it gives the app's own words. Two things come out: how much is said
// across every professional's session (for check.py to hold "quiet" in place), and a written
// run-through of a few sessions for the owner to read (Docs/session-script.md).
struct TalkRow: Encodable {
    var name: String
    var swings: Int
    var spokenTo: Int
    var words: Int
    var longest: Int
}
var talk: [String: SessionScript.Talk] = [:]
for (_, swings) in byPlayer.sorted(by: { $0.key < $1.key }) where swings.count >= Reference.sessionSwingsNeeded {
    let own = Array(swings.reversed())
    // A first session has no usual to compare with; a returning golfer's usual is their own swings.
    talk["quietFirst", default: .init()].add(SessionScript.play(swings: swings, choice: .area(.auto), voice: .whenOff, coaching: false).calls)
    talk["quietReturning", default: .init()].add(SessionScript.play(swings: swings, choice: .area(.auto), history: own, voice: .whenOff, coaching: false).calls)
    talk["quietOnTempo", default: .init()].add(SessionScript.play(swings: swings, choice: .area(.tempo), history: own, voice: .whenOff, coaching: false).calls)
    talk["everySwing", default: .init()].add(SessionScript.play(swings: swings, choice: .area(.auto), history: own, voice: .always, coaching: false).calls)
    talk["headphones", default: .init()].add(SessionScript.play(swings: swings, choice: .area(.auto), history: own, voice: .whenOff, coaching: true).calls)
}

/// One session written out: each swing's line on the screen and what each voice setting says.
func scene(_ title: String, _ about: String, swings: [SwingMetrics], choice: PracticeChoice, history: [SwingMetrics] = []) -> String {
    func cell(_ text: String?) -> String { (text ?? "(silent)").replacingOccurrences(of: "|", with: "/") }
    let quiet = SessionScript.play(swings: swings, choice: choice, history: history, voice: .whenOff, coaching: false)
    let every = SessionScript.play(swings: swings, choice: choice, history: history, voice: .always, coaching: false)
    let ears = SessionScript.play(swings: swings, choice: choice, history: history, voice: .whenOff, coaching: true)
    var md = "## \(title)\n\n\(about)\n\n"
    md += "| Swing | On the screen | Quiet voice (the default) | Voice after every swing | Headphones in |\n|---|---|---|---|---|\n"
    for (i, call) in quiet.calls.enumerated() {
        let screen = [call.title, call.value, call.standing].compactMap { $0 }.joined(separator: " · ")
        md += "| \(i + 1) | \(cell(screen)) | \(cell(call.spoken)) | \(cell(every.calls[i].spoken)) | \(cell(ears.calls[i].spoken)) |\n"
    }
    if let (i, note) = quiet.calls.enumerated().compactMap({ i, call in call.note.map { (i, $0) } }).first {
        md += "\nOpening a result adds a line about the miss, for example on swing \(i + 1): \"\(note)\"\n"
    }
    let s = quiet.summary
    md += "\nWhen the session ends, the summary screen says:\n\n> **\(s.headline)**\n"
    if let comparison = s.comparison { md += ">\n> \(comparison)\n" }
    md += ">\n> \(s.detail)\n"
    if let drill = s.drill { md += ">\n> \(drill)\n" }
    md += "\nSaid aloud at the end, only if you end it from the watch or have headphones in: \"\(quiet.spokenSummary)\"\n\n"
    return md
}

/// The professional with the most clips from one angle that a fault can be added to.
func mostClips(_ view: String) -> [Clip] {
    let groups = clips.filter { $0.key.hasSuffix("\t" + view) }.mapValues { $0.filter { $0.bender != nil } }
    let best = groups.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.first?.value ?? []
    return Array(best.prefix(8))
}
func cycle(_ sizes: [Double], _ count: Int) -> [Double] { (0..<count).map { sizes[$0 % sizes.count] } }

var script = """
# What a range session sounds like

This is written by the app's own code, not by hand. Range mode decides what to show and say
after each swing in one place (`SwingLab/Models/SessionScript.swift`), and the real-swing check
replays tour professionals' tracked swings through it as if they were a practice session. Every
build writes this page again and fails if it differs from this copy, so what you read here is
what the app does. To change it on purpose: `Tools/checks.sh`, top of the file.

The swings are GolfDB reference clips (credit in `Tools/baseline/CREDITS.md`), eight from one
professional, as measured or with a fault of known size added to the tracked joints. They are
not an amateur's swings, and nothing here has been heard on a real phone.

How to read the tables: "On the screen" is the one line that shows for eight seconds. The next
three columns are what is said aloud under each setting. "(silent)" means nothing is said.
With headphones connected, the headphone column applies whatever the Voice setting is.


"""
let line = mostClips("down-the-line")
if line.count >= Reference.sessionSwingsNeeded {
    let asMeasured = line.map { $0.metrics }
    script += scene("1. A first session with little wrong",
                    "A professional's swings as measured. \"Working on\" is left on Automatic, and there are no earlier swings to compare with.",
                    swings: asMeasured, choice: .area(.auto))
    let hips = cycle([22, 4, 26, 18, 2, 24, 20, 6], line.count)
    let first = zip(line, hips).map { $0.with("hipsToBall", $1) }
    script += scene("2. Hips move toward the ball on most swings",
                    "The same swings with the hips moved toward the ball by impact on six of the eight. Automatic, no earlier swings.",
                    swings: first, choice: .area(.auto))
    let later = zip(line, cycle([8, 0, 10, 6, 14, 0, 9, 12], line.count)).map { $0.with("hipsToBall", $1) }
    script += scene("3. The next session: smaller, but still there",
                    "Less hip movement than session 2, which is now the golfer's usual. No swing is far out, but the middle one is past the tighter line a whole session is held to.",
                    swings: later, choice: .area(.auto), history: first.reversed())
    let over = zip(line, cycle([70, 10, 80, 60, 15, 75, 65, 5], line.count)).map { $0.with("handsOut", $1) }
    script += scene("4. Working on a slice",
                    "\"My miss is: slice\" is chosen, and the hands are thrown outward on the way down on five of the eight.",
                    swings: over, choice: .miss(.slice))
    script += scene("5. Working on tempo",
                    "\"Working on\" is set to Tempo. The swings are as measured, and the same swings are the golfer's usual.",
                    swings: asMeasured, choice: .area(.tempo), history: asMeasured.reversed())
}
let faceOnClips = mostClips("face-on")
if faceOnClips.count >= Reference.sessionSwingsNeeded {
    let sway = zip(faceOnClips, cycle([24, 5, 28, 20, 3, 26, 22, 8], faceOnClips.count)).map { $0.with("sway", $1) }
    script += scene("6. Filmed face-on, sliding off the ball going back",
                    "Another professional filmed face-on, with the hips slid away from the target in the backswing on most swings. Automatic.",
                    swings: sway, choice: .area(.auto))
}

// The lines about the setup and the phone, taken from the same rules range mode runs.
var minder = RangeMinder()
let fine = RangeMinder.Look(framing: .good, spot: (x: 0.5, y: 0.5))
_ = minder.step(fine, t: 0)
let ready = minder.step(fine, t: RangeMinder.readyAfter + 0.1) ?? ""
var cut = fine; cut.framing = .cutOff
_ = minder.step(cut, t: 10)
_ = minder.step(cut, t: 10 + RangeMinder.settle + 0.1)
_ = minder.step(fine, t: 20)
let better = minder.step(fine, t: 20 + RangeMinder.readyAfter + 0.1) ?? ""
var dim = fine; dim.lightOK = false
let dimLine = minder.step(dim, t: 30) ?? ""
var care = PhoneCare()
let full = care.step(heat: .fine, battery: nil, charging: false, fps: 240, freeGB: 1).say ?? ""
let hot = care.step(heat: .hot, battery: nil, charging: false, fps: 240).say ?? ""
let tooHot = care.step(heat: .tooHot, battery: nil, charging: false, fps: 60).say ?? ""
let battery20 = care.step(heat: .fine, battery: 0.2, charging: false, fps: 60).say ?? ""
let battery10 = care.step(heat: .fine, battery: 0.1, charging: false, fps: 60).say ?? ""
script += "## Everything else it can say during a session\n\n"
script += "None of these is said with Voice set to Never, or over a result.\n\n"
script += "| When | What is said |\n|---|---|\n"
script += "| You have stood still in a good spot for two seconds (once, and again after a rest) | \(ready) |\n"
let problemNames: [RangeMinder.Problem: String] = [
    .cutOff: "Part of you is out of the picture", .tooFar: "You are small in the picture", .tooClose: "No room around you in the picture",
    .offCentre: "You are near the edge of the picture", .moving: "The phone keeps moving", .leaning: "The phone leans or tips"]
for problem in RangeMinder.Problem.allCases {
    script += "| \(problemNames[problem] ?? problem.rawValue), for a few seconds (at most twice each) | \(problem.spoken) |\n"
}
script += "| The problem is fixed | \(better) |\n"
script += "| Poor light (once) | \(dimLine) |\n"
script += "| Phone getting hot (once; it drops to 60 pictures a second by itself) | \(hot) |\n"
script += "| Phone too hot (once) | \(tooHot) |\n"
script += "| Battery (once each) | \(battery20) \(battery10) |\n"
script += "| Under 2 GB free (once) | \(full) |\n"
script += """

Five more lines live in the range screen itself and are copied here by hand: "Resting. Step
back in to carry on." (nobody in the picture for three minutes), the club's name when you
change club from the watch, "Missed the start of that swing.", "Something is wrong with the
camera. Check the phone." and "Saved for replay. Free analyses are used up this month." (once
a session). With Voice on "After every swing" a practice swing gets "Practice swing, not saved."


"""

// How much is said, over every professional with five or more clips from one angle.
func talkLine(_ name: String, _ label: String) -> String {
    guard let t = talk[name], t.swings > 0 else { return "" }
    let share = String(format: "%.0f", 100 * Double(t.spokenTo) / Double(t.swings))
    let words = String(format: "%.1f", Double(t.words) / Double(t.swings))
    return "| \(label) | \(t.spokenTo) of \(t.swings) (\(share)%) | \(words) | \(t.longest) |\n"
}
script += "## How much it talks to a professional\n\n"
script += "Every professional with five or more clips from one angle, each set treated as a session, \"Working on\" on Automatic unless it says otherwise.\n\n"
script += "| Setting | Swings spoken after | Words per swing | Longest line, in words |\n|---|---|---|---|\n"
script += talkLine("quietFirst", "Quiet voice, first session")
script += talkLine("quietReturning", "Quiet voice, with a usual to compare with")
script += talkLine("quietOnTempo", "Quiet voice, working on tempo")
script += talkLine("everySwing", "Voice after every swing")
script += talkLine("headphones", "Headphones in")
try script.write(toFile: args[3] + ".script.md", atomically: true, encoding: .utf8)
let talkRows = talk.sorted { $0.key < $1.key }.map { TalkRow(name: $0.key, swings: $0.value.swings, spokenTo: $0.value.spokenTo, words: $0.value.words, longest: $0.value.longest) }
try encoder.encode(talkRows).write(to: URL(fileURLWithPath: args[3] + ".talk"))
print("evaluate: \(count) clips, a full swing found in \(found)")
