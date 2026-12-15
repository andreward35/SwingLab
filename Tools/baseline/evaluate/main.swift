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
            default:
                break
            }
            return frame
        }
    }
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
    if let times = dump.ct, let others = dump.o, times.count == others.count {
        var chosen: [Int: [Int]] = [:]
        for (i, row) in dump.p.enumerated() where i < dump.t.count { chosen[dump.t[i]] = row }
        let crowd = times.enumerated().map { i, stamp in
            CrowdFrame(t: Double(stamp) / 100000,
                       bodies: ((chosen[stamp].map { [$0] } ?? []) + others[i]).map(unpack).filter { !$0.isEmpty })
        }
        frames = PersonPicker.pick(crowd, aspect: dump.aspect)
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
    var bent: [String: [Double]] = [:]
    let moments = label.events.map { Double($0) / dump.fps }
    let lengths = frames.compactMap { frame -> Double? in
        guard let s = frame.point(.leftShoulder) ?? frame.point(.rightShoulder), let h = frame.point(.leftHip) ?? frame.point(.rightHip) else { return nil }
        return Double(hypot((s.x - h.x) * dump.aspect, s.y - h.y))
    }.sorted()
    if metrics.tempoRatio != nil, let lefty = metrics.detectedLeftHanded, moments.count >= 6, moments[5] > moments[3], moments[3] > moments[0], !lengths.isEmpty {
        let bender = Bender(frames: frames, aspect: dump.aspect, torso: lengths[lengths.count / 2], toward: lefty ? -1 : 1,
                            address: moments[0], top: moments[3], impact: moments[5])
        let faceOn = label.view == "face-on"
        let trials: [(String, Double, (SwingMetrics) -> Double?)] = faceOn
            ? [("sway", 25, { $0.swayPct }), ("hangBack", 30, { $0.hipShiftImpactPct })]
            : [("hipsToBall", 25, { $0.hipDriftPct }), ("standUp", 20, { $0.postureChange })]
        for (fault, size, reading) in trials {
            let after = SwingAnalyzer(track: PoseTrack(aspect: dump.aspect, frames: bender.bent(fault, by: size)),
                                      leftHanded: false, faceOn: faceOn).analyze()
            if let was = reading(metrics), let now = reading(after) { bent[fault] = [size, now, was] }
        }
    }
    let row = Row(id: dump.id, view: label.view, slow: label.slow, club: label.club, sex: label.sex, player: label.player,
                  fps: dump.fps, frames: dump.frames, tracked: frames.count, wrists: wrists,
                  labelTimes: label.events.map { Double($0) / dump.fps }, liveKept: liveKept, spotted: spotted, spottedSlower: spottedSlower, spottedSparse: spottedSparse,
                  bent: bent.isEmpty ? nil : bent, metrics: metrics)
    if let line = try? encoder.encode(row), let text = String(data: line, encoding: .utf8) {
        out += text + "\n"
    }
    count += 1
    if metrics.tempoRatio != nil {
        found += 1
        byPlayer[label.player.trimmingCharacters(in: .whitespaces) + "\t" + label.view, default: []].append(metrics)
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
print("evaluate: \(count) clips, a full swing found in \(found)")
