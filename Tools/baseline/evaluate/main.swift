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
    var events: [Int]
}
var labels: [Int: Label] = [:]
for line in try String(contentsOfFile: args[2], encoding: .utf8).split(separator: "\n").dropFirst() {
    let cells = line.split(separator: "\t").map(String.init)
    guard cells.count >= 7, let id = Int(cells[0]) else { continue }
    labels[id] = Label(view: cells[1], slow: cells[2] == "1", club: cells[3], sex: cells[4],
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

struct Row: Encodable {
    var id: Int
    var view: String
    var slow: Bool
    var club: String
    var sex: String
    var fps: Double
    var frames: Int             // frames in the clip
    var tracked: Int            // frames where a body was found
    var wrists: Int             // frames where at least one wrist was found
    var labelTimes: [Double]    // the eight hand-labelled moments, in seconds
    var liveKept: Double?       // share of the golfer's frames in which the live camera's follower was on them
    var spotted: [[Double]]?    // swings range mode would have seen: [hands first up, hands back down] in seconds
    var metrics: SwingMetrics
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
var out = ""
var count = 0, found = 0
let files = try FileManager.default.contentsOfDirectory(atPath: args[1]).filter { $0.hasSuffix(".json") }
for name in files.sorted(by: { (Int($0.dropLast(5)) ?? 0) < (Int($1.dropLast(5)) ?? 0) }) {
    guard let data = FileManager.default.contents(atPath: args[1] + "/" + name),
          let dump = try? JSONDecoder().decode(Dump.self, from: data),
          let label = labels[dump.id], dump.fps > 0 else { continue }
    var frames: [PoseFrame] = []
    var liveKept: Double?
    var spotted: [[Double]]?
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
    } else {
        for (i, row) in dump.p.enumerated() where i < dump.t.count && row.count == Joint.allCases.count * 3 {
            frames.append(PoseFrame(t: Double(dump.t[i]) / 100000, joints: unpack(row)))
        }
    }
    let wrists = frames.filter { $0.point(.leftWrist) != nil || $0.point(.rightWrist) != nil }.count
    let track = PoseTrack(aspect: dump.aspect, frames: frames)
    let metrics = SwingAnalyzer(track: track, leftHanded: false, faceOn: label.view == "face-on").analyze()
    let row = Row(id: dump.id, view: label.view, slow: label.slow, club: label.club, sex: label.sex,
                  fps: dump.fps, frames: dump.frames, tracked: frames.count, wrists: wrists,
                  labelTimes: label.events.map { Double($0) / dump.fps }, liveKept: liveKept, spotted: spotted, metrics: metrics)
    if let line = try? encoder.encode(row), let text = String(data: line, encoding: .utf8) {
        out += text + "\n"
    }
    count += 1
    if metrics.tempoRatio != nil { found += 1 }
}
try out.write(toFile: args[3], atomically: true, encoding: .utf8)
print("evaluate: \(count) clips, a full swing found in \(found)")
