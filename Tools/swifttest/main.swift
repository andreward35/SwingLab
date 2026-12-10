import Foundation

// Runs the app's real swing analysis (SwingAnalyzer.swift) on simulated swings with known
// timings and checks the answers. Built and run by the cloud build on every push.

var failures = 0
func check(_ ok: Bool, _ message: String) {
    if !ok { failures += 1; print("  FAIL: \(message)") }
}
func fmt(_ v: Double, _ d: Int = 2) -> String { String(format: "%.\(d)f", v) }

print("== Timing accuracy (20 simulated swings per row; some start with a waggle or a practice swing) ==")
print("fps  jitter  found  tempo error mean / worst   takeaway   top     impact  (ms, mean)")
for fps in [30.0, 60.0, 120.0] {
    for noise in [0.0, 0.003, 0.006] {
        var found = 0
        var tempoErrors: [Double] = []
        var takeawayErrors: [Double] = [], topErrors: [Double] = [], impactErrors: [Double] = []
        for seed in 0..<20 {
            var g = SyntheticSwing()
            g.fps = fps
            g.noise = noise
            g.seed = UInt64(seed + 1)
            g.back = 0.75 + 0.02 * Double(seed % 10)
            g.down = 0.24 + 0.01 * Double(seed % 7)
            g.waggle = seed % 3 == 0
            g.practice = seed % 5 == 0
            let (track, truth) = g.make()
            let m = SwingAnalyzer(track: track, leftHanded: false).analyze()
            guard let a = m.addressTime, let t = m.topTime, let i = m.impactTime, let ratio = m.tempoRatio else { continue }
            found += 1
            tempoErrors.append((ratio - truth.tempo) / truth.tempo * 100)
            takeawayErrors.append((a - truth.takeaway) * 1000)
            topErrors.append((t - truth.top) * 1000)
            impactErrors.append((i - truth.impact) * 1000)
        }
        func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
        let worst = tempoErrors.max { abs($0) < abs($1) } ?? 0
        print("\(Int(fps))".padding(toLength: 5, withPad: " ", startingAt: 0)
              + fmt(noise, 3) + "   \(found)/20   "
              + "\(fmt(mean(tempoErrors), 1))% / \(fmt(worst, 1))%".padding(toLength: 27, withPad: " ", startingAt: 0)
              + "\(fmt(mean(takeawayErrors), 0))".padding(toLength: 11, withPad: " ", startingAt: 0)
              + "\(fmt(mean(topErrors), 0))".padding(toLength: 8, withPad: " ", startingAt: 0)
              + fmt(mean(impactErrors), 0))
        check(found == 20, "\(Int(fps)) fps, jitter \(noise): only \(found)/20 swings detected")
        check(abs(mean(tempoErrors)) < (fps < 60 ? 12 : 6), "\(Int(fps)) fps, jitter \(noise): mean tempo error \(fmt(mean(tempoErrors), 1))%")
        check(abs(worst) < 45, "\(Int(fps)) fps, jitter \(noise): worst tempo error \(fmt(worst, 1))%")
    }
}

print("\n== Scenarios ==")
func run(_ label: String, _ configure: (inout SyntheticSwing) -> Void, leftHanded: Bool = false,
         _ verify: (SwingMetrics, SyntheticSwing.Truth) -> Void) {
    var g = SyntheticSwing()
    configure(&g)
    let (track, truth) = g.make()
    let m = SwingAnalyzer(track: track, leftHanded: leftHanded, faceOn: g.faceOn).analyze()
    let tempo = m.tempoRatio.map { fmt($0) } ?? "none"
    print("\(label): tempo \(tempo) (true \(fmt(truth.tempo))), findings: \(m.findings.map { $0.title }.joined(separator: " | "))")
    verify(m, truth)
}

run("Eight-times slow motion at 30 fps", { $0.fps = 30; $0.timeScale = 8 }) { m, truth in
    check(m.tempoRatio != nil && abs((m.tempoRatio ?? 0) - truth.tempo) / truth.tempo < 0.2, "slow motion tempo off")
}
run("Quick 2:1 swing", { $0.back = 0.6; $0.down = 0.3 }) { m, _ in
    check((m.tempoRatio ?? 9) < 2.4, "2:1 swing should read under 2.4")
    check(m.findings.contains { $0.title.contains("quick backswing") }, "2:1 swing should be flagged quick")
}
run("Slow 4:1 swing", { $0.back = 1.2; $0.down = 0.3 }) { m, _ in
    check((m.tempoRatio ?? 0) > 3.6, "4:1 swing should read above 3.6")
}
run("Early extension 20% + standing up", { $0.earlyExtension = 0.2; $0.standUp = 0.3 }) { m, _ in
    check(abs((m.hipDriftPct ?? 0) - 20) < 5, "hip drift should be about 20%, got \(m.hipDriftPct ?? -99)")
    check(m.findings.contains { $0.title == "Early extension" && $0.drill != nil }, "early extension finding with drill missing")
    check((m.postureChange ?? 0) < -5, "posture change should be clearly negative, got \(m.postureChange ?? -99)")
}
run("Clean swing, no faults", { _ in }) { m, _ in
    check(abs(m.hipDriftPct ?? 99) < 4, "clean swing should have little hip drift")
    check(abs(m.postureChange ?? 99) < 4, "clean swing should hold posture")
    check((m.spineAngleAddress ?? 0) > 30 && (m.spineAngleAddress ?? 0) < 50, "address spine angle should be about 40°")
    check(!m.findings.contains { $0.severity == .fault }, "clean swing should have no faults")
}
run("Left-handed flag on a right-handed clip (hips move away from 'ball')", { $0.earlyExtension = 0.2 }, leftHanded: true) { m, _ in
    check((m.hipDriftPct ?? 0) < -10, "direction should flip for left-handers")
}
run("Face-on with 25% sway", { $0.faceOn = true; $0.sway = 0.25 }) { m, _ in
    check(abs((m.swayPct ?? 0) - 25) < 6, "sway should be about 25%, got \(m.swayPct ?? -99)")
    check(m.findings.contains { $0.title == "Sway off the ball" }, "sway finding missing")
    check(m.spineAngleAddress == nil, "face-on clips should not report down-the-line spine angle")
}
run("30% of wrist detections missing", { $0.noise = 0.004 }) { _, _ in }
do {
    var g = SyntheticSwing(); g.noise = 0.004
    var (track, truth) = g.make()
    for i in track.frames.indices where i % 10 < 3 {
        track.frames[i].joints["leftWrist"] = nil
        track.frames[i].joints["rightWrist"] = nil
    }
    let m = SwingAnalyzer(track: track, leftHanded: false).analyze()
    print("  with dropouts: tempo \(m.tempoRatio.map { fmt($0) } ?? "none") (true \(fmt(truth.tempo)))")
    check(m.tempoRatio != nil && abs((m.tempoRatio ?? 0) - truth.tempo) / truth.tempo < 0.25, "dropouts broke tempo")
}
do {
    var g = SyntheticSwing(); g.rest = 3; g.back = 0.0001; g.down = 0.0001; g.follow = 0.0001; g.hold = 0.0001
    let stillTrack = PoseTrack(aspect: SyntheticSwing.aspect, frames: Array(g.make().track.frames.prefix(170)))
    let m = SwingAnalyzer(track: stillTrack, leftHanded: false).analyze()
    print("Golfer standing still: tempo \(m.tempoRatio.map { fmt($0) } ?? "none"), findings: \(m.findings.map { $0.title }.joined(separator: " | "))")
    check(m.tempoRatio == nil, "no swing should mean no tempo")
}

print(failures == 0 ? "\nALL CHECKS PASSED" : "\n\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
