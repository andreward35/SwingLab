import Foundation
#if canImport(CryptoKit)
import CryptoKit          // on a Mac. The Linux check machine skips the signature tests below.
#endif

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
    // Described, never marked down: studies find better golfers quicker if anything.
    check(m.findings.contains { $0.title.contains("quicker than tour players") && $0.severity == .good && $0.drill == nil }, "2:1 swing should be described as quicker than tour players and not marked down")
    check(FocusArea.tempo.row(m)?.severity == .good && FocusArea.tempo.row(m)?.headline == "Quicker than tour tempo", "a quick tempo is not off on the scorecard")
}
run("4:1 swing (normal for a tour player)", { $0.back = 1.2; $0.down = 0.3 }) { m, _ in
    check(abs((m.tempoRatio ?? 0) - 4) < 0.5, "4:1 swing should read about 4")
    check(!m.findings.contains { $0.title.contains("than tour players") }, "4:1 is inside the tour range and should not be remarked on")
}
run("Very slow 6:1 swing", { $0.back = 1.8; $0.down = 0.3 }) { m, _ in
    check((m.tempoRatio ?? 0) > 5.5, "6:1 swing should read above 5.5")
    check(m.findings.contains { $0.title.contains("slower than tour players") && $0.severity == .good }, "6:1 swing should be described as slower than tour players and not marked down")
    check(!m.findings.contains { $0.detail.contains("takeaway") }, "tempo comes with no instruction to speed up or slow down")
}
run("Early extension 30% + standing up", { $0.earlyExtension = 0.3; $0.standUp = 0.3 }) { m, _ in
    check(abs((m.hipDriftPct ?? 0) - 30) < 5, "hip drift should be about 30%, got \(m.hipDriftPct ?? -99)")
    check(m.findings.contains { $0.title == "Early extension" && $0.drill != nil }, "early extension finding with drill missing")
    check((m.postureChange ?? 0) < -5, "posture change should be clearly negative, got \(m.postureChange ?? -99)")
}
run("Clean swing, no faults", { _ in }) { m, _ in
    check(abs(m.hipDriftPct ?? 99) < 4, "clean swing should have little hip drift")
    check(abs(m.postureChange ?? 99) < 4, "clean swing should hold posture")
    check((m.spineAngleAddress ?? 0) > 30 && (m.spineAngleAddress ?? 0) < 50, "address spine angle should be about 40°")
    check(!m.findings.contains { $0.severity == .fault }, "clean swing should have no faults")
}
run("Wrong handedness switch on a right-handed clip (app should detect and ignore it)", { $0.earlyExtension = 0.3 }, leftHanded: true) { m, _ in
    check(m.detectedLeftHanded == false, "should detect a right-handed swing")
    check(abs((m.hipDriftPct ?? 0) - 30) < 5, "hip drift should still read about +30%, got \(m.hipDriftPct ?? -99)")
    check((m.spineAngleAddress ?? 0) > 30, "spine angle sign should be right despite the switch")
}
run("Mirrored clip (left-handed golfer), switch left off", { $0.earlyExtension = 0.3; $0.mirrored = true }) { m, _ in
    check(m.detectedLeftHanded == true, "should detect a left-handed swing")
    check(abs((m.hipDriftPct ?? 0) - 30) < 5, "left-hander hip drift should read about +30%, got \(m.hipDriftPct ?? -99)")
    check(m.findings.contains { $0.title == "Early extension" }, "left-hander early extension finding missing")
}
run("Camera sliding sideways 15% during a clean swing", { $0.cameraDrift = 0.15 }) { m, _ in
    check(abs(m.hipDriftPct ?? 99) < 5, "camera drift should not look like early extension, got \(m.hipDriftPct ?? -99)")
    check((m.headMoveImpactPct ?? 99) < 15, "camera drift should not look like head movement, got \(m.headMoveImpactPct ?? -99)")
}
run("Checkpoints and tempo wording", { _ in }) { m, truth in
    check(m.midBackswingTime != nil && m.midDownswingTime != nil && m.finishTime != nil, "mid-backswing, mid-downswing or finish missing")
    if let a = m.addressTime, let mb = m.midBackswingTime, let t = m.topTime, let md = m.midDownswingTime, let i = m.impactTime, let f = m.finishTime {
        check(a < mb && mb < t && t < md && md < i && i < f, "checkpoints out of order")
    }
    check(m.tempoFrames?.back == 27 && m.tempoFrames?.down == 9, "0.9 s / 0.3 s should read 27/9, got \(String(describing: m.tempoFrames))")
    print("  tempo note: \(m.tempoDescription ?? "none")")
}
run("Face-on with 35% sway", { $0.faceOn = true; $0.sway = 0.35 }) { m, _ in
    check(abs((m.swayPct ?? 0) - 35) < 6, "sway should be about 35%, got \(m.swayPct ?? -99)")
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


print("\n== 3D turn and kinematic sequence (simulated 3D skeleton) ==")
func logistic(_ u: Double, centre: Double, width: Double = 0.15) -> Double {
    func sig(_ x: Double) -> Double { 1 / (1 + exp(-x)) }
    return (sig((u - centre) / width) - sig(-centre / width)) / (sig((1 - centre) / width) - sig(-centre / width))
}
func make3D(pelvisPeak: Double, chestPeak: Double, handsPeak: Double, flip: Double = 1) -> Pose3DTrack {
    var frames: [Pose3DFrame] = []
    let fps = 120.0, back = 0.9, down = 0.3
    let n = Int((back + down * 1.3) * fps)
    for k in 0...n {
        let t = Double(k) / fps
        var pelvis: Double, chest: Double, hand: Double
        if t <= back {
            let e = 0.5 - 0.5 * cos(.pi * t / back)
            pelvis = 45 * e; chest = 90 * e; hand = 0
        } else {
            let u = (t - back) / down
            pelvis = 45 - 85 * logistic(u, centre: pelvisPeak)
            chest = 90 - 120 * logistic(u, centre: chestPeak)
            hand = 2.6 * logistic(u, centre: handsPeak)
        }
        let p = flip * pelvis * .pi / 180, c = flip * chest * .pi / 180
        let bend = 35.0 * .pi / 180
        let cs: [Double] = [0, 0.5 * cos(bend), 0.5 * sin(bend)]
        func f(_ v: [Double]) -> [Float] { v.map { Float($0) } }
        let wrist: [Double] = [0.6 * cos(hand), 0.1, 0.6 * sin(hand)]
        frames.append(Pose3DFrame(t: t, joints: [
            "root": f([0, 0, 0]), "centerShoulder": f(cs),
            "leftHip": f([-0.15 * cos(p), 0, -0.15 * sin(p)]), "rightHip": f([0.15 * cos(p), 0, 0.15 * sin(p)]),
            "leftShoulder": f([cs[0] - 0.2 * cos(c), cs[1], cs[2] - 0.2 * sin(c)]),
            "rightShoulder": f([cs[0] + 0.2 * cos(c), cs[1], cs[2] + 0.2 * sin(c)]),
            "leftWrist": f(wrist), "rightWrist": f(wrist)
        ]))
    }
    return Pose3DTrack(frames: frames)
}
for flip in [1.0, -1.0] {
    let track = make3D(pelvisPeak: 0.4, chestPeak: 0.6, handsPeak: 0.85, flip: flip)
    let topIndex = track.index(nearest: 0.9)
    let sign = Kinematics.turnSign(track, topIndex: topIndex)
    let top = Kinematics.angles(track, at: topIndex ?? 0, sign: sign)
    let address = Kinematics.angles(track, at: 0, sign: sign)
    print("turn direction \(flip > 0 ? "A" : "B"): pelvis \(fmt(top.pelvisTurn ?? -1, 0))°, chest \(fmt(top.chestTurn ?? -1, 0))°, difference \(fmt(top.xFactor ?? -1, 0))°, forward bend at address \(fmt(address.chestBend ?? -1, 0))°")
    check(abs((top.pelvisTurn ?? 0) - 45) < 3, "pelvis turn at top should be 45")
    check(abs((top.chestTurn ?? 0) - 90) < 3, "chest turn at top should be 90")
    check(abs((top.xFactor ?? 0) - 45) < 4, "chest minus pelvis should be 45")
    check(abs((address.chestBend ?? 0) - 35) < 2, "forward bend should be 35")
    if let s = Kinematics.sequence(track, topTime: 0.9, impactTime: 1.2) {
        print("  good sequence: \(s.order.joined(separator: " > ")), peaks pelvis \(fmt(s.pelvisPeak, 0))°/s chest \(fmt(s.chestPeak, 0))°/s hands \(fmt(s.handsPeak, 1)) m/s")
        check(s.isProximalToDistal, "pelvis > chest > hands sequence should be recognised")
        check(abs(s.pelvisPeakTime - (0.9 + 0.4 * 0.3)) < 0.02, "pelvis peak time off")
        check(abs(s.handsPeakTime - (0.9 + 0.85 * 0.3)) < 0.02, "hands peak time off")
    } else { check(false, "no kinematic sequence produced") }
}
// What Apple's 3D request gave for one professional's swing down the line, on a cloud Mac:
// each joint in the body's own frame, the first three columns of its camera matrix, and where
// the joints are in the picture (540 x 960, fractions of each side, y up).
do {
    let turnAtAddress: [[Float]] = [[-0.053, 0.060, -0.997], [0.383, 0.923, 0.035], [0.922, -0.380, -0.072]]
    let turnAtTop: [[Float]] = [[0.841, -0.269, -0.470], [0.279, 0.959, -0.048], [0.464, -0.091, 0.881]]
    func seen(_ own: [Float], _ turn: [[Float]]) -> [Float] { Pose3DFrame.seenByCamera(own, turn: turn) ?? [0, 0, 0] }
    func frame(_ t: Double, _ turn: [[Float]], leftShoulder: [Float], rightShoulder: [Float]) -> Pose3DFrame {
        Pose3DFrame(t: t, joints: [
            "root": seen([0, 0, 0], turn),
            "leftHip": seen([0.156, 0, 0], turn), "rightHip": seen([-0.156, 0, 0], turn),
            "leftShoulder": seen(leftShoulder, turn), "rightShoulder": seen(rightShoulder, turn)
        ])
    }
    let address = frame(0, turnAtAddress, leftShoulder: [0.132, 0.521, 0.104], rightShoulder: [-0.206, 0.499, 0.095])
    let top = frame(0.8, turnAtTop, leftShoulder: [0.291, 0.491, 0.135], rightShoulder: [-0.042, 0.561, 0.096])

    // Down the line at address the hips point along the camera's own line, not across the picture.
    let hipAcross: Float = abs(address.joints["leftHip"]![0])
    let hipAlong: Float = abs(address.joints["leftHip"]![2])
    check(hipAcross < 0.02 && abs(hipAlong - 0.156) < 0.01, "at address down the line the hip line points along the camera's line")

    // The lead shoulder sits where the picture has it: 59 picture points across and 91 up from the hips.
    let shoulder: [Float] = address.joints["leftShoulder"]!
    let slope: Double = Double(shoulder[0] / shoulder[1])
    let pictureSlope: Double = ((0.500 - 0.390) * 540) / ((0.552 - 0.457) * 960)
    check(abs(slope - pictureSlope) < 0.05, "a shoulder turned to the camera's view sits where the picture has it")

    // At the top the hips have turned to lie across the picture, as wide as the picture shows them.
    let pointsPerMetre: Double = (0.552 - 0.457) * 960 / Double(shoulder[1])
    let hipWidth: Double = Double(top.joints["leftHip"]![0] - top.joints["rightHip"]![0])
    let pictureWidth: Double = (0.445 - 0.348) * 540 / pointsPerMetre
    check(abs(hipWidth - pictureWidth) < 0.03, "at the top the hips are as wide across as the picture shows them")

    let pair = Pose3DTrack(frames: [address, top])
    let pelvis: Double = abs(pair.turns("leftHip", "rightHip")[1] ?? 0)
    let chest: Double = abs(pair.turns("leftShoulder", "rightShoulder")[1] ?? 0)
    print("  from Apple's numbers for one professional: pelvis turned \(fmt(pelvis, 0))°, chest \(fmt(chest, 0))° from address to the top")
    check(pelvis > 40 && pelvis < 80, "the pelvis turns between address and the top (it read 0 when the body's own frame was used)")
    check(chest > 40 && chest < 110, "the chest turns between address and the top")
    check(Pose3DFrame.seenByCamera([1, 2], turn: turnAtTop) == nil, "a joint with numbers missing is left out")
}

if let s = Kinematics.sequence(make3D(pelvisPeak: 0.8, chestPeak: 0.6, handsPeak: 0.4), topTime: 0.9, impactTime: 1.2) {
    print("  arms-first sequence: \(s.order.joined(separator: " > "))")
    check(!s.isProximalToDistal && s.order.first == "Hands", "arms-first swing should be flagged")
} else { check(false, "no kinematic sequence for arms-first case") }


print("\n== Impact by sound, focus scorecard and spoken result ==")
do {
    // 0.4 s of quiet range noise with a sharp click at 0.2371 s.
    let rate = 48000.0
    var noiseSeed: UInt64 = 7
    func noise() -> Float {
        noiseSeed = noiseSeed &* 6364136223846793005 &+ 1442695040888963407
        return Float(Double(noiseSeed >> 11) / Double(1 << 53) - 0.5)
    }
    var audio = (0..<Int(rate * 0.4)).map { _ in noise() * 0.02 }
    let clickAt = 0.2371
    let first = Int(clickAt * rate)
    for i in 0..<Int(rate * 0.004) { audio[first + i] += Float(0.8 * exp(-Double(i) / 60.0) * sin(Double(i) * 0.9)) }
    let hit = ImpactSound.find(in: audio, sampleRate: rate, startTime: 1.0)
    let expected = 1.0 + clickAt - ImpactSound.soundTravelDelay
    print("click placed at \(fmt(1.0 + clickAt, 4)) s; heard at \(hit.map { fmt($0.time + ImpactSound.soundTravelDelay, 4) } ?? "nothing") s, \(hit.map { fmt($0.strength, 0) } ?? "-") dB above background")
    check(hit != nil && abs((hit?.time ?? 0) - expected) < 0.002, "click should be located within 2 ms")
    let quiet = (0..<Int(rate * 0.4)).map { _ in noise() * 0.02 }
    check(ImpactSound.find(in: quiet, sampleRate: rate, startTime: 0) == nil, "plain noise should not count as a strike")
}
do {
    var g = SyntheticSwing(); g.fps = 30; g.noise = 0.004
    let (track, truth) = g.make()
    let plain = SwingAnalyzer(track: track, leftHanded: false).analyze()
    let heard = SwingAnalyzer(track: track, leftHanded: false, impactSoundTime: truth.impact).analyze()
    print("30 fps clip, true tempo \(fmt(truth.tempo)): from video alone \(fmt(plain.tempoRatio ?? 0)), with the strike heard \(fmt(heard.tempoRatio ?? 0))")
    check(heard.impactTime == truth.impact, "impact should come from the sound")
    let far = SwingAnalyzer(track: track, leftHanded: false, impactSoundTime: truth.impact + 0.6).analyze()
    check(far.impactSoundTime == nil, "a sound far from the swing should be ignored")
}
do {
    var g = SyntheticSwing(); g.earlyExtension = 0.3; g.standUp = 0.3
    var bad = SwingAnalyzer(track: g.make().track, leftHanded: false).analyze()
    let good = SwingAnalyzer(track: SyntheticSwing().make().track, leftHanded: false).analyze()
    check(FocusArea.mostCommonFault(in: [bad, bad, good]) == .earlyExtension, "automatic focus should pick early extension")
    check(FocusArea.mostCommonFault(in: [good, good]) == .tempo, "with no faults, automatic focus falls back to tempo")
    let card = bad.scorecard(focus: .earlyExtension)
    check(card.headline?.severity == .fault && card.rows.count >= 3, "scorecard should lead with the focus fault")
    print("spoken, faulty swing: \(bad.spokenSummary(focus: .earlyExtension))")
    print("spoken, clean swing:  \(good.spokenSummary(focus: .earlyExtension))")
    bad.ballStruck = false
    print("spoken, practice:     \(bad.spokenSummary(focus: .posture))")
    check(good.spokenSummary(focus: .earlyExtension).contains("Hips stayed back"), "clean swing should say hips stayed back")
}


print("\n== Apple Watch wrist detector (simulated wrist rotation at 100 samples a second) ==")
func wristTrace(back: Double, down: Double, peak: Double, waggle: Bool = false, seed: UInt64 = 3) -> (samples: [(Double, Double)], takeaway: Double, top: Double, impact: Double) {
    var s = seed
    func noise() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return (Double(s >> 11) / Double(1 << 53) - 0.5) * 0.3
    }
    var out: [(Double, Double)] = []
    var t = 0.0
    func run(_ duration: Double, _ f: (Double) -> Double) {
        let n = Int(duration * 100)
        for k in 0..<n { out.append((t, max(0, f(Double(k) / Double(n)) + noise()))); t += 0.01 }
    }
    run(1.0) { _ in 0.15 }
    if waggle { run(0.5) { u in 2.5 * sin(.pi * u) }; run(0.6) { _ in 0.15 } }
    let takeaway = t
    run(back) { u in 0.2 + 4.5 * sin(.pi * u) }
    let top = t
    run(down) { u in 0.2 + (peak - 0.2) * u * u }
    let impact = t
    run(0.35) { u in peak * (1 - u) * (1 - u) }
    run(1.0) { _ in 0.2 }
    return (out, takeaway, top, impact)
}
func detect(_ samples: [(Double, Double)]) -> [WristSwing] {
    let detector = WristSwingDetector()
    return samples.compactMap { detector.add(time: $0.0, rate: $0.1) }
}
for (label, back, down, waggle) in [("3:1 swing", 0.9, 0.3, false), ("2:1 swing", 0.6, 0.3, false), ("4:1 swing with a waggle first", 1.2, 0.3, true)] {
    let trace = wristTrace(back: back, down: down, peak: 22, waggle: waggle)
    let found = detect(trace.samples)
    if let s = found.first {
        print("\(label): felt tempo \(fmt(s.tempo)) (true \(fmt(back / down))); takeaway off by \(fmt((s.takeaway - trace.takeaway) * 1000, 0)) ms, top \(fmt((s.top - trace.top) * 1000, 0)) ms, impact \(fmt((s.impact - trace.impact) * 1000, 0)) ms")
        check(found.count == 1, "\(label): should be exactly one swing, got \(found.count)")
        check(abs(s.tempo - back / down) / (back / down) < 0.25, "\(label): wrist tempo off by more than 25%")
    } else {
        check(false, "\(label): swing not detected")
    }
}
do {
    // Things that are not swings: waving an arm, a practice waggle, walking.
    let wave = wristTrace(back: 0.9, down: 0.3, peak: 6)
    check(detect(wave.samples).isEmpty, "a slow arm movement should not count as a swing")
    var jab: [(Double, Double)] = []
    for k in 0..<300 { let t = Double(k) * 0.01; jab.append((t, k > 150 && k < 165 ? 20 : 0.2)) }
    check(detect(jab).isEmpty, "a sudden jerk with no backswing should not count as a swing")
    print("arm wave and sudden jerk: correctly ignored")
}


print("\n== Invites and the free monthly limit ==")
do {
    let phone = AccessRules.makeDeviceCode()
    let other = AccessRules.makeDeviceCode()
    check(phone.count == 8 && phone != other, "device codes should be 8 characters and differ")
    #if canImport(CryptoKit)
    // A throwaway key pair stands in for the owner's.
    let owner = Curve25519.Signing.PrivateKey()
    let publicKey = owner.publicKey.rawRepresentation.base64EncodedString()
    func invite(for device: String, signer: Curve25519.Signing.PrivateKey = owner) -> String {
        let signature = (try? signer.signature(for: AccessRules.message(for: device))) ?? Data()
        return signature.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    let code = invite(for: phone)
    print("device code \(AccessRules.display(phone)), invite code is \(code.count) characters")
    check(AccessRules.isValid(invite: code, deviceCode: phone, publicKeyBase64: publicKey), "the right code should work on its own phone")
    check(AccessRules.isValid(invite: " " + code + "\n", deviceCode: AccessRules.display(phone).lowercased(), publicKeyBase64: publicKey), "spaces, dashes and case should not matter")
    check(!AccessRules.isValid(invite: code, deviceCode: other, publicKeyBase64: publicKey), "a code must not work on another phone")
    check(!AccessRules.isValid(invite: invite(for: phone, signer: Curve25519.Signing.PrivateKey()), deviceCode: phone, publicKeyBase64: publicKey), "a code signed by someone else must be refused")
    var tampered = Array(code); tampered[10] = tampered[10] == "A" ? "B" : "A"
    check(!AccessRules.isValid(invite: String(tampered), deviceCode: phone, publicKeyBase64: publicKey), "an altered code must be refused")
    check(!AccessRules.isValid(invite: code, deviceCode: phone, publicKeyBase64: ""), "with no owner key set, nothing is accepted")
    check(!AccessRules.isValid(invite: "hello", deviceCode: phone, publicKeyBase64: publicKey), "junk must be refused")
    #else
    print("invite signatures: NOT CHECKED on this machine (needs Apple's CryptoKit; the Mac build checks them)")
    #endif

    var usage = UsageRecord()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
    let december = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23))!
    let january = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 1))!
    for _ in 0..<3 { usage.add(in: AccessRules.monthKey(december, calendar: calendar)) }
    check(usage.used(in: AccessRules.monthKey(december, calendar: calendar)) == 3, "three analyses in December should count as three")
    check(usage.used(in: AccessRules.monthKey(january, calendar: calendar)) == 0, "the count should reset in January")

    // Months are counted on the Western calendar whatever the phone is set to.
    check(AccessRules.months.identifier == .gregorian, "membership months use the Western calendar")
    let someDay = Date(timeIntervalSince1970: 1_797_000_000)        // December 2026
    check(AccessRules.monthKey(someDay) == "2026-12", "the month is written with the Western year (\(AccessRules.monthKey(someDay)))")
    check(AccessRules.monthKey(someDay, calendar: Calendar(identifier: .buddhist)) != "2026-12", "a Buddhist calendar would have written a different year")
    usage.add(in: AccessRules.monthKey(january, calendar: calendar))
    check(usage == UsageRecord(month: "2027-01", count: 1), "January should start again from one")
    check(AccessRules.nextReset(after: december, calendar: calendar) == calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!, "reset should be the first of next month")
    print("monthly count resets; months are counted on the Western calendar")

    #if canImport(CryptoKit)
    // The real owner key built into the app, checked against a code made by the same tool
    // the "Make invite code" job uses (OpenSSL), for the made-up device code TESTTEST.
    let sample = "c2Elfi0Rkq_40LsEvHoSP-XLT7ecds_705ykW_aCnHp3-XYJ7VjakQuI_FV9e0febt6JJDx9DlhhRaJvU4HKCA"
    check(AccessRules.isValid(invite: sample, deviceCode: "TEST-TEST"), "a code from the invite tool should be accepted by the app's built-in key")
    check(!AccessRules.isValid(invite: sample, deviceCode: "TESTTESU"), "and refused for any other device code")
    print("right phone accepted; wrong phone, wrong signer, altered and junk codes refused")
    print("built-in owner key: accepts a code made by the invite tool, refuses it for another phone")
    #endif

    // Clock tampering. The allowance must only refill when the real date has been seen online.
    func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    func used(_ c: ClockGuard, _ u: UsageRecord) -> Int { u.used(in: c.confirmedMonth) }

    var clock = ClockGuard()
    var count = UsageRecord()
    AccessRules.begin(&clock, now: day(2026, 12, 13), calendar: calendar)
    for _ in 0..<3 { count.add(in: clock.confirmedMonth) }
    check(used(clock, count) == 3, "three used in December")
    // Cheat 1: set the phone's date forward a month, stay offline.
    check(AccessRules.awaitingOnlineCheck(clock, now: day(2027, 1, 20), calendar: calendar), "a later phone date should ask for an online check")
    check(used(clock, count) == 3, "setting the phone's date forward must not refill the allowance")
    // Cheat 2: go online while the phone's date is wrong. The internet still says December.
    AccessRules.confirm(&clock, usage: &count, networkNow: day(2026, 12, 14), calendar: calendar)
    check(used(clock, count) == 3, "an online check in the same real month must not refill the allowance")
    // Honest: the real new month arrives and the app sees it online.
    AccessRules.confirm(&clock, usage: &count, networkNow: day(2027, 1, 2), calendar: calendar)
    check(used(clock, count) == 0 && clock.confirmedMonth == "2027-01", "a real new month, confirmed online, refills the allowance")
    // Cheat 3: an older date from the network can't wind the month back once confirmed.
    count.add(in: clock.confirmedMonth)
    AccessRules.confirm(&clock, usage: &count, networkNow: day(2026, 11, 5), calendar: calendar)
    check(clock.confirmedMonth == "2027-01" && used(clock, count) == 1, "the confirmed month must never go backwards")
    // Cheat 4: first open the app offline with the clock set far ahead, use it up, then go online.
    var early = ClockGuard()
    var earlyCount = UsageRecord()
    AccessRules.begin(&early, now: day(2027, 6, 1), calendar: calendar)
    for _ in 0..<3 { earlyCount.add(in: early.confirmedMonth) }
    AccessRules.confirm(&early, usage: &earlyCount, networkNow: day(2026, 12, 13), calendar: calendar)
    check(early.confirmedMonth == "2026-12" && used(early, earlyCount) == 3, "a false start with the clock ahead must not earn a second allowance")
    check(AccessRules.resetDate(afterMonth: "2026-12", calendar: calendar) == calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!, "reset date from a month key")
    print("clock tricks: date set forward, wrong date online, date wound back and a false start all leave the count unchanged; a real new month refills it")
}

print("\n== Session summary, personal baseline and quiet voice ==")
do {
    func swing(hips: Double, posture: Double = -2, head: Double = 8, tempo: Double = 3.0, struck: Bool? = true) -> SwingMetrics {
        var m = SwingMetrics()
        m.impactTime = 1; m.addressTime = 0; m.topTime = 0.75
        m.hipDriftPct = hips; m.postureChange = posture; m.headMoveImpactPct = head; m.tempoRatio = tempo
        m.ballStruck = struck
        return m
    }
    // Ten swings: hips move in seven of them; the head is off once.
    let hips: [Double] = [24, 3, 25, 23, 2, 26, 22, 24, 4, 23]
    var session = hips.map { swing(hips: $0) }
    session[4].headMoveImpactPct = 50
    let summary = SessionSummary.make(swings: session)
    print("ten swings: \(summary.headline). \(summary.detail)")
    check(summary.mainFault?.area == .earlyExtension, "the repeating fault should be early extension")
    check(summary.mainFault?.flagged == 7 && summary.mainFault?.measured == 10, "hips should be flagged in 7 of 10")
    check(summary.headline.contains("7 of 10"), "headline should say 7 of 10")
    check(summary.lines.first { $0.area == .head }?.repeating == false, "one bad head reading must not count as repeating")
    check(summary.drill != nil, "a repeating fault should come with one drill")

    // One bad swing in six is a one-off, not a pattern.
    let oneOff = SessionSummary.make(swings: [3, 2, 24, 4, 3, 2].map { swing(hips: $0) })
    print("one bad swing in six: \(oneOff.headline). \(oneOff.detail)")
    check(oneOff.mainFault == nil, "a single bad swing must not become the main fault")
    check(SessionSummary.isRepeating(flagged: 2, of: 6) == false && SessionSummary.isRepeating(flagged: 3, of: 6), "repeating needs half the swings and at least three in a session of six")
    check(SessionSummary.isRepeating(flagged: 1, of: 1) == false && SessionSummary.isRepeating(flagged: 2, of: 3), "repeating in short sessions")

    // A steady lean that no single swing's limit catches: every swing between 9% and 12% is
    // "in range", but a middle of 11% over eight swings is further than nine in ten tour players.
    let leaning = SessionSummary.make(swings: [11, 10.5, 11.5, 9, 11, 12, 11.5, 10].map { swing(hips: $0) })
    print("eight swings a little toward the ball: \(leaning.headline). \(leaning.detail)")
    check(leaning.mainFault == nil && leaning.mainTendency?.area == .earlyExtension, "a steady 11% should be called a tendency, not a fault")
    check(leaning.headline == "Hips tend toward the ball" && leaning.drill != nil, "the tendency is the headline and comes with one drill")
    check(leaning.lines.first { $0.area == .posture }?.tendency == nil, "areas near the professionals' middle have no tendency")
    check(SessionSummary.make(swings: [11, 10.5, 11.5, 11].map { swing(hips: $0) }).mainTendency == nil, "four swings are too few to call a tendency")
    check(SessionSummary.make(swings: [8, 7, 9, 8, 6, 9, 8, 7].map { swing(hips: $0) }).mainTendency == nil, "8% is inside what most tour players average")
    check(summary.mainTendency == nil && summary.lines.allSatisfy { $0.tendency == nil || $0.typical.severity == .good },
          "a session with a repeating fault leads with the fault, and a flagged area is never also a tendency")
    // Tempo is the golfer's own. Quick or slow but steady: shown, never the headline.
    let quick = SessionSummary.make(swings: [2.5, 2.45, 2.55, 2.5, 2.6, 2.5].map { swing(hips: 2, tempo: $0) })
    let slow = SessionSummary.make(swings: [5.8, 5.7, 6.0, 5.9, 5.8, 6.1].map { swing(hips: 2, tempo: $0) })
    print("steady slow tempo: \(slow.headline). \(slow.detail)")
    check(quick.mainTendency == nil && quick.mainFault == nil && quick.headline == "Nothing kept standing out" && quick.detail.contains("quicker than most tour players"),
          "a steady quick tempo is the golfer's own rhythm (\(quick.headline). \(quick.detail))")
    check(slow.mainFault == nil && slow.drill == nil && slow.detail.hasPrefix("Every other measured area was inside the tour range") && slow.detail.contains("slower than most tour players") && slow.lines.first { $0.area == .tempo }?.ownRhythm == true,
          "a steady slow tempo, off on every swing, is not the thing to work on (\(slow.headline))")
    let slowAndHips = SessionSummary.make(swings: [5.8, 5.7, 6.0, 5.9, 5.8, 6.1].map { swing(hips: 24, tempo: $0) })
    check(slowAndHips.mainFault?.area == .earlyExtension && slowAndHips.detail.contains("your own rhythm"), "with a steady slow tempo, the body fault leads and the tempo is still explained")
    check(SessionSummary.isSteadyTempo([5.8, 6.0]) && !SessionSummary.isSteadyTempo([2.2, 5.8]) && !SessionSummary.isSteadyTempo([3.0]), "two readings are enough to tell steady from not")
    // Not steady but mostly inside the tour range: where a tempo sits is never the thing to
    // work on, so there is no "quick side" or "slow side" any more.
    let quickLean = SessionSummary.make(swings: [2.5, 2.0, 3.2, 2.5, 2.1, 3.1, 2.5].map { swing(hips: 2, tempo: $0) })
    let slowLean = SessionSummary.make(swings: [5.1, 4.2, 6.0, 4.0, 6.1, 4.1, 5.9].map { swing(hips: 2, tempo: $0) })
    check(quickLean.mainTendency == nil && slowLean.mainTendency == nil && FocusArea.tempo.tendency(sessionMiddle: 2.5) == nil && FocusArea.tempo.tendency(sessionMiddle: 5.2) == nil,
          "tempo has no quick or slow tendency (\(quickLean.headline) / \(slowLean.headline))")
    let mostlySlow = SessionSummary.make(swings: [4.7, 4.3, 5.8, 7.0, 7.1].map { swing(hips: 2, tempo: $0) })
    check(mostlySlow.headline == "Tempo kept changing" && mostlySlow.detail.contains("4.3 : 1 to 7.1 : 1") && !mostlySlow.headline.lowercased().contains("slow"),
          "outside the tour range on most swings and not steady leads as changing, never as slow (\(mostlySlow.headline))")
    let allOver = SessionSummary.make(swings: [2.0, 6.0, 2.1, 6.2, 3.3, 2.2, 6.1].map { swing(hips: 2, tempo: $0) })
    print("quick and slow by turns: \(allOver.headline). \(allOver.detail)")
    check(allOver.headline == "Tempo kept changing" && allOver.detail.contains("2.0 : 1 to 6.2 : 1") && allOver.drill != nil, "quick on some swings and slow on others is named as changing (\(allOver.headline))")
    // Half the swings past the limit, the middle swing just inside it: the headline names the fault, not the good reading.
    let halfOff = SessionSummary.make(swings: [14, 9, 14, 9, 14, 9].map { swing(hips: $0) })
    check(halfOff.mainFault?.area == .earlyExtension && halfOff.headline.hasSuffix("in 3 of 6 swings")
          && !halfOff.headline.hasPrefix(FocusArea.earlyExtension.row(value: 2)!.headline), "a fault in half the swings is named as the fault (\(halfOff.headline))")
    // Two at once: posture is nearly at its one-swing limit, hips only just past the session one.
    let two = SessionSummary.make(swings: (0..<6).map { _ in swing(hips: 10.2, posture: -10.9) })
    check(two.mainTendency?.area == .posture && two.lines.filter { $0.tendency != nil }.count == 2, "the more pronounced of two tendencies leads")
    check(Reference.hipsTowardBall.leans(10.5) && !Reference.hipsTowardBall.leans(9.5) && Reference.hipShiftAtImpact.leans(6) && !Reference.hipShiftAtImpact.leans(10),
          "session limits sit inside the one-swing limits")

    // Edge cases: one swing, no swings, clips saved without measurements.
    check(SessionSummary.make(swings: [swing(hips: 30)]).mainFault == nil, "one swing can't be a pattern")
    check(SessionSummary.make(swings: []).headline == "No swings measured", "empty session")
    check(SessionSummary.make(swings: [SwingMetrics(), SwingMetrics()]).measuredCount == 0, "unmeasured clips aren't counted as measured")
    check(SessionSummary.make(swings: [swing(hips: 2, struck: false), swing(hips: 3)]).practiceCount == 1, "practice swings are counted")

    // Personal baseline: this golfer usually moves 24%. A 16% swing is better for them, 32% worse, 25% about usual.
    let history = [23, 25, 24, 22, 26, 24, 23, 25].map { swing(hips: $0, tempo: 2.5) }
    let baseline = PersonalBaseline.make(from: history)
    check(abs((baseline.areas[.earlyExtension]?.usual ?? 0) - 24) < 0.01, "usual hip movement should be 24")
    check(baseline.standing(.earlyExtension, swing(hips: 16)) == .better, "16% should be better than a usual 24%")
    check(baseline.standing(.earlyExtension, swing(hips: 32)) == .worse, "32% should be worse than a usual 24%")
    check(baseline.standing(.earlyExtension, swing(hips: 25)) == .usual, "25% should be about a usual 24%")
    // Tempo is judged against the golfer's own 2.5 : 1, not against 3 : 1.
    check(abs((baseline.usualTempo ?? 0) - 2.5) < 0.01, "usual tempo should be 2.5")
    check(baseline.standing(.tempo, swing(hips: 3, tempo: 2.5)) != .worse, "their own usual tempo must not read as worse")
    check(baseline.standing(.tempo, swing(hips: 3, tempo: 3.3)) == .worse, "0.8 away from their own tempo should read as worse")
    // Too little history: no baseline, so no comparison is shown.
    let thin = PersonalBaseline.make(from: Array(history.prefix(4)))
    check(thin.areas.isEmpty && thin.standing(.earlyExtension, swing(hips: 6)) == nil, "fewer than five swings gives no baseline")
    // Unmeasured clips don't count toward the baseline.
    check(PersonalBaseline.make(from: Array(history.prefix(4)) + [SwingMetrics(), SwingMetrics()]).areas.isEmpty, "unmeasured clips must not count toward the baseline")
    // A session compared with the baseline.
    let improved = SessionSummary.make(swings: [14, 13, 15, 14].map { swing(hips: $0) }, baseline: baseline)
    print("improved session: \(improved.headline). \(improved.comparison ?? "-")")
    check(improved.mainFault?.standing == .better && improved.comparison == "That's better than your usual.", "a 14% session against a usual 24% should read as better")

    // Sessions split on gaps longer than 45 minutes.
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let dates = [0, 60, 300, 4000, 4100, 90000].map { t0.addingTimeInterval(Double($0)) }
    check(SessionMath.sessions(dates: dates) == [0..<3, 3..<5, 5..<6], "sessions should split on long gaps")
    check(SessionMath.sessions(dates: []).isEmpty && SessionMath.sessions(dates: [t0]) == [0..<1], "session edge cases")
    check(SessionMath.median([3, 1, 2]) == 2 && SessionMath.median([4, 1, 2, 3]) == 2.5 && SessionMath.median([]) == nil, "median")

    // Quiet voice: silent when the focus area was fine or no swing was found, brief when it was off.
    check(VoiceMode.whenOff.line(for: swing(hips: 3), focus: .earlyExtension) == nil, "a good swing should be silent")
    let said = VoiceMode.whenOff.line(for: swing(hips: 24), focus: .earlyExtension)
    print("quiet voice, hips moved: \(said ?? "(silent)")")
    check(said == "Hips moved toward the ball. 24 percent.", "an off swing should get one short line")
    check(VoiceMode.whenOff.line(for: SwingMetrics(), focus: .earlyExtension) == nil, "no swing found should be silent")
    check(VoiceMode.never.line(for: swing(hips: 24), focus: .earlyExtension) == nil, "never means never")
    check(VoiceMode.always.line(for: swing(hips: 3), focus: .earlyExtension)?.contains("Hips stayed back") == true, "every-swing voice still speaks on good swings")

    // Headphone coaching: a verdict and one pointer after every swing.
    let off = Coaching.line(for: swing(hips: 24), focus: .earlyExtension)
    let fine = Coaching.line(for: swing(hips: 3), focus: .earlyExtension)
    var lifted = swing(hips: 3); lifted.headRisePct = 15
    let fineButHead = Coaching.line(for: lifted, focus: .earlyExtension)
    // A head that travels far is never a fault, so it is not brought up after a good swing.
    check(Coaching.line(for: swing(hips: 3, head: 50), focus: .earlyExtension) == "Good. Hips stayed back. Same again.", "a far-travelling head is not a fault to interrupt for")
    let progress = Coaching.line(for: swing(hips: 14), focus: .earlyExtension, baseline: baseline)
    print("headphones, hips moved:   \(off)")
    print("headphones, clean swing:  \(fine)")
    print("headphones, head moved:   \(fineButHead)")
    print("headphones, improving:    \(progress)")
    check(off == "Hips moved toward the ball, 24 percent. Next swing, stay against a wall behind you until the ball has gone.", "an off swing gets the verdict and one pointer")
    check(fine == "Good. Hips stayed back. Same again.", "a clean swing gets a short confirmation")
    check(fineButHead == "Good. Hips stayed back. Watch this: head lifted.", "a clean focus area with another fault mentions that fault")
    check(progress.contains("Still better than your usual."), "an off swing that beats the golfer's usual should say so")
    check(Coaching.line(for: SwingMetrics(), focus: .earlyExtension) == "Didn't catch a full swing.", "no swing found")
    check(Coaching.line(for: swing(hips: 3, struck: false), focus: .earlyExtension).hasPrefix("Practice swing."), "practice swings are named")
    // Tempo: never "slower" or "quicker" against the professionals, only the golfer's own usual.
    let quickTempo = Coaching.line(for: swing(hips: 3, tempo: 2.0), focus: .tempo)
    let offOwn = Coaching.line(for: swing(hips: 3, tempo: 3.3), focus: .tempo, baseline: baseline)
    let onOwn = Coaching.line(for: swing(hips: 3, tempo: 2.5), focus: .tempo, baseline: baseline)
    print("headphones, quick tempo:  \(quickTempo)")
    print("headphones, off own beat: \(offOwn)")
    check(quickTempo == "Tempo 2.0 to 1. Everything else looks good." && !quickTempo.lowercased().contains("slow"), "a quick backswing is told its number and nothing to fix (\(quickTempo))")
    check(offOwn == "Tempo 3.3 to 1. Off your usual rhythm. Next swing, the same beat as your usual.", "a tempo off the golfer's own usual says so (\(offOwn))")
    check(onOwn == "Tempo 2.5 to 1. Your usual rhythm. Same again.", "their own usual tempo, quick for a tour player, is confirmed (\(onOwn))")
    check(VoiceMode.whenOff.line(for: swing(hips: 3, tempo: 2.0), focus: .tempo) == nil && VoiceMode.whenOff.line(for: swing(hips: 3, tempo: 2.5), focus: .tempo, baseline: baseline) == nil,
          "the quiet voice says nothing about a tempo that is quick for a tour player or the golfer's usual")
    check(VoiceMode.whenOff.line(for: swing(hips: 3, tempo: 3.3), focus: .tempo, baseline: baseline) == "Tempo off your usual rhythm. 3.3 to 1.", "the quiet voice speaks up for a tempo off the golfer's own usual")
    check(baseline.phrase(.tempo, swing(hips: 3, tempo: 3.3)) == "Off your usual rhythm" && baseline.phrase(.tempo, swing(hips: 3, tempo: 2.5)) == "Your usual rhythm", "tempo has no better or worse, only the golfer's usual rhythm")
    // One reading of tempo is only good to about 15%, so "off your usual" needs a bigger gap.
    check(baseline.standing(.tempo, swing(hips: 3, tempo: 3.0)) == .usual && baseline.standing(.tempo, swing(hips: 3, tempo: 2.0)) == .usual,
          "a tempo within a quarter of the golfer's usual 2.5 is their usual rhythm")
    check(baseline.standing(.tempo, swing(hips: 3, tempo: 3.3)) == .worse && baseline.standing(.tempo, swing(hips: 3, tempo: 1.8)) == .worse,
          "a tempo more than a quarter from the golfer's usual, either way, is off their rhythm")
    check(Coaching.line(for: swing(hips: 3, tempo: 2.0), focus: .tempo) == "Tempo 2.0 to 1. Everything else looks good.", "with no usual yet, a tempo line says how the rest looked")

    // What range mode shows and says, decided in one place (SessionScript).
    let usual = PersonalBaseline.make(from: [23, 25, 24, 22, 26, 24, 23, 25].map { swing(hips: $0, tempo: 2.5) })
    func call(_ m: SwingMetrics, _ choice: PracticeChoice, recent: [SwingMetrics] = [], voice: VoiceMode = .whenOff, coaching: Bool = false) -> SwingCall {
        SessionScript.call(for: m, choice: choice, recent: recent.isEmpty ? [m] : recent, baseline: usual, voice: voice, coaching: coaching)
    }
    let offBeat = swing(hips: 3, tempo: 3.4)
    // Automatic with nothing off lands on tempo. The golfer did not choose it, so the quiet voice stays quiet.
    check(call(offBeat, .area(.auto)).focus == .tempo && call(offBeat, .area(.auto)).spoken == nil && call(offBeat, .area(.auto)).standing == "Off your usual rhythm",
          "Automatic falling back to tempo shows it and says nothing")
    check(call(offBeat, .area(.tempo)).spoken == "Tempo off your usual rhythm. 3.4 to 1.", "a golfer working on tempo hears when it is off their usual")
    check(call(offBeat, .miss(.slice)).spoken == nil, "working on a miss with nothing off is silent too")
    check(call(offBeat, .area(.tempo), voice: .always).spoken == "Tempo off your usual rhythm. 3.4 to 1.", "the every-swing voice says the same about an off-rhythm swing")
    check(call(offBeat, .area(.auto), voice: .never, coaching: true).spoken?.hasPrefix("Tempo 3.4 to 1. Off your usual rhythm.") == true, "headphone coaching speaks whatever the Voice setting")
    let hipsOff = call(swing(hips: 24), .area(.auto))
    check(hipsOff.focus == .earlyExtension && hipsOff.title == "Hips moved toward the ball" && hipsOff.value == "24%" && hipsOff.standing == "About your usual"
          && hipsOff.spoken == "Hips moved toward the ball. 24 percent.", "an off swing: the line on the screen and one short spoken line")
    check(call(SwingMetrics(), .area(.auto)).title == "No full swing found" && call(SwingMetrics(), .area(.auto)).spoken == nil, "no swing found is shown and not spoken")
    // A whole session: the usual is fixed when it starts, and Automatic follows what keeps being off.
    let played = SessionScript.play(swings: [3, 24, 25, 4, 23].map { swing(hips: $0) }, choice: .area(.auto), voice: .whenOff, coaching: false)
    check(played.calls.map { $0.spoken == nil } == [true, false, false, true, false], "the quiet voice speaks after the off swings only")
    check(played.calls.allSatisfy { $0.standing == nil } && played.summary.mainFault?.area == .earlyExtension && played.spokenSummary.hasPrefix("Session over. 5 swings."),
          "a first session has no usual to compare with, and ends with its summary")
    var talk = SessionScript.Talk()
    talk.add(played.calls)
    check(talk.swings == 5 && talk.spokenTo == 3 && talk.longest == 7 && talk.words == 21, "how much was talk is counted (\(talk.spokenTo) lines, \(talk.words) words)")

    // No cue names a body part to hold or move, and none says how fast to swing.
    for area in FocusArea.measured {
        let cue = (Coaching.cue(area, swing(hips: 24, tempo: 2.0)) ?? "").lowercased()
        for word in ["backside", "chest", "hips", "hip", "hands", "head", "weight", "slower", "quicker", "faster"] {
            check(!cue.split { !$0.isLetter }.map(String.init).contains(word), "\(area.rawValue): the spoken pointer should not be about \"\(word)\" (\(cue))")
        }
    }
    check(Coaching.line(for: swing(hips: 3), focus: .sway) == "Swing saved.", "no reading for the focus area and nothing else wrong")
    for area in FocusArea.measured {
        check(Coaching.line(for: swing(hips: 24, posture: -17, head: 50, tempo: 2.0), focus: area).split(separator: " ").count <= 22, "\(area.rawValue): coaching line should stay short")
    }
}

print("\n== Limits taken from professional swings ==")
do {
    // A swing with the numbers a typical tour player measures must not be criticised anywhere.
    var pro = SwingMetrics()
    pro.addressTime = 0; pro.topTime = 0.85; pro.impactTime = 1.1
    pro.tempoRatio = Reference.tempo.typical
    pro.spineAngleAddress = Reference.spineAtAddress.typical
    pro.postureChange = Reference.postureChange.typical
    pro.hipDriftPct = Reference.hipsTowardBall.typical
    pro.headMoveImpactPct = Reference.headTravel.typical
    pro.headRisePct = Reference.headRise.typical
    let rows = FocusArea.measured.compactMap { $0.row(pro) }
    print("typical tour numbers: " + rows.map { "\($0.name) \($0.value) \($0.severity.rawValue)" }.joined(separator: ", "))
    check(rows.count >= 4 && rows.allSatisfy { $0.severity == .good }, "a typical tour swing should read as good everywhere")

    // The edge of the tour range is still fine; beyond it is not.
    check(Reference.tempo.severity(2.5) == .good && Reference.tempo.severity(4.8) == .good, "2.5 and 4.8 are tour tempos")
    check(Reference.tempo.severity(2.0) == .watch && Reference.tempo.severity(6.0) == .watch, "2.0 and 6.0 are outside the tour range")
    check(Reference.postureChange.severity(-8) == .good && Reference.postureChange.severity(-13) == .watch
          && Reference.postureChange.severity(-18) == .fault, "posture limits")
    check(Reference.hipsTowardBall.severity(10) == .good && Reference.hipsTowardBall.severity(15) == .watch
          && Reference.hipsTowardBall.severity(25) == .fault, "hip limits")
    check(Reference.sway.severity(12) == .good && Reference.sway.severity(22) == .watch && Reference.sway.severity(30) == .fault, "sway limits")
    check(Reference.hipShiftAtImpact.severity(15) == .good && Reference.hipShiftAtImpact.severity(-3) == .watch, "hip shift limits")

    // The head: sinking is normal, lifting is the fault, and a lot of travel is flagged either way.
    check(Reference.head(travel: 22, rise: -16) == (.good, .none), "a head that sinks a little is steady")
    check(Reference.head(travel: 12, rise: 8) == (.watch, .lifting), "a head that comes up is flagged even if it moved little")
    check(Reference.head(travel: 20, rise: 15) == (.fault, .lifting), "a head that lifts a lot is a fault")
    check(Reference.head(travel: 50, rise: -10) == (.watch, .travelling), "a lot of head travel is worth watching, never a fault: tour players' heads move too")
    check(Reference.head(travel: 30, rise: -40) == (.watch, .dropping), "sinking a very long way is worth watching")
    check(Reference.head(travel: 30, rise: nil) == (.good, .none), "face-on clips judge travel only")
    var lifter = pro
    lifter.headRisePct = 9
    check(FocusArea.head.row(lifter)?.headline == "Head came up a little", "the scorecard should name a lifting head")
    var faceOn = pro
    faceOn.swayPct = 6; faceOn.headRisePct = 9
    check(FocusArea.head.row(faceOn)?.severity == .good, "head rise is not judged on face-on clips")

    // Chart bands follow the same limits.
    check(Reference.tempo.chartLines == [2.4, 5.5], "tempo chart lines")
    // A limit on one side only draws one line: never a made-up second one.
    check(Reference.hipsTowardBall.chartLines == [12], "hip chart line")
    check(Reference.postureChange.chartLines == [-11], "posture chart line")
    check(Reference.clubSteepening.chartLines.isEmpty, "club steepening has no chart line")
    check(Reference.clubSteepening.chartNote == nil, "club steepening has no chart note")
    let chartNotes: [String] = [Reference.tempo, Reference.hipsTowardBall, Reference.postureChange].compactMap { $0.chartNote }
    check(chartNotes.count == 3 && Set(chartNotes).count == 3, "each kind of limit has its own chart note")
    check(chartNotes.allSatisfy { $0.contains("professionals") && !$0.lowercased().contains("good") },
          "a chart describes against the professionals, it does not call a range good")
}

print("\n== Diagnostics record ==")
do {
    let utc = TimeZone(identifier: "UTC")!
    let noon = Date(timeIntervalSince1970: 1_797_250_867)      // 2026-12-14 12:21:07 UTC
    check(LogBuffer.stamp(noon, timeZone: utc) == "12-14 12:21:07", "time stamp, got \(LogBuffer.stamp(noon, timeZone: utc))")

    var log = LogBuffer()
    log.add("Range: camera set to 1920x1080 at 240 fps", at: noon, timeZone: utc)
    log.add("two\nlines", at: noon.addingTimeInterval(1), timeZone: utc)
    check(log.lines.count == 2 && !log.lines[1].contains("\n"), "an event stays on one line")
    check(log.text.hasPrefix("12-14 12:21:07  Range: camera set"), "oldest first")
    check(log.newestFirst.hasPrefix("12-14 12:21:08  two lines"), "newest first for reading")

    log.add(String(repeating: "x", count: 5000), at: noon, timeZone: utc)
    check((log.lines.last?.count ?? 0) <= LogBuffer.lineLength + 20, "a long event is cut short")

    for i in 0..<(LogBuffer.limit + 50) { log.add("event \(i)", at: noon, timeZone: utc) }
    check(log.lines.count == LogBuffer.limit, "the record keeps only the newest \(LogBuffer.limit) events")
    check(log.lines.last?.hasSuffix("event \(LogBuffer.limit + 49)") == true, "the newest event is kept")

    let reloaded = LogBuffer(text: log.text)
    check(reloaded.lines == log.lines, "the record survives being saved and read back")
    var cleared = reloaded
    cleared.clear()
    check(cleared.text.isEmpty, "clearing empties it")
    print("record holds \(log.lines.count) events, \(log.text.utf8.count / 1024) KB")
}

print("\n== Choosing the golfer when other people are in the picture ==")
do {
    /// The same joints, made bigger or smaller about the middle of the body and moved sideways.
    func moved(_ joints: [String: JointPoint], scale: Double, dx: Double, dy: Double = 0) -> [String: JointPoint] {
        let cx = joints.values.map { $0.x }.reduce(0, +) / Double(joints.count)
        let cy = joints.values.map { $0.y }.reduce(0, +) / Double(joints.count)
        return joints.mapValues { JointPoint(x: cx + (($0.x - cx) * scale) + dx, y: cy + (($0.y - cy) * scale) + dy, c: $0.c) }
    }
    func sameFrames(_ a: [PoseFrame], _ b: [PoseFrame]) -> Bool {
        guard a.count == b.count else { return false }
        for (x, y) in zip(a, b) {
            guard x.t == y.t, let p = x.joints["leftWrist"], let q = y.joints["leftWrist"], p.x == q.x, p.y == q.y else { return false }
        }
        return true
    }
    var g = SyntheticSwing()
    g.fps = 60
    let (golfer, truth) = g.make()
    let aspect = golfer.aspect
    let still = golfer.frames[0].joints

    // A bigger person standing still beside the golfer: the old rule (biggest body) follows them.
    let bystander = moved(still, scale: 1.3, dx: 0.3)
    let crowd = golfer.frames.map { CrowdFrame(t: $0.t, bodies: [bystander, $0.joints]) }
    let picked = PersonPicker.pick(crowd, aspect: aspect)
    check(sameFrames(picked, golfer.frames), "with a bigger bystander, the person who swings should be chosen")
    let m = SwingAnalyzer(track: PoseTrack(aspect: aspect, frames: picked), leftHanded: false).analyze()
    check(m.tempoRatio != nil && abs((m.tempoRatio ?? 0) / truth.tempo - 1) < 0.15, "the swing should still be measured, got \(String(describing: m.tempoRatio))")
    let oldRule = PoseTrack(aspect: aspect, frames: golfer.frames.map { PoseFrame(t: $0.t, joints: bystander) })
    check(SwingAnalyzer(track: oldRule, leftHanded: false).analyze().tempoRatio == nil, "following the bystander finds no swing (what used to happen)")

    // The golfer drops out of some frames and the bystander comes and goes.
    var patchy: [CrowdFrame] = []
    var expected: [PoseFrame] = []
    for (i, frame) in golfer.frames.enumerated() {
        var bodies: [[String: JointPoint]] = []
        if i % 3 != 0 { bodies.append(bystander) }
        if i % 11 != 5 { bodies.append(frame.joints); expected.append(frame) }
        if !bodies.isEmpty { patchy.append(CrowdFrame(t: frame.t, bodies: bodies)) }
    }
    check(sameFrames(PersonPicker.pick(patchy, aspect: aspect), expected), "gaps in the tracking should not split the golfer in two")

    // Somebody swinging in the next bay, smaller in the picture.
    let twoGolfers = golfer.frames.map { CrowdFrame(t: $0.t, bodies: [moved($0.joints, scale: 0.6, dx: -0.3), $0.joints]) }
    check(sameFrames(PersonPicker.pick(twoGolfers, aspect: aspect), golfer.frames), "of two people swinging, the bigger one is the golfer")

    // A neighbour of the same size swinging in the next bay: the one in the middle is the golfer.
    let sameSize = golfer.frames.map { CrowdFrame(t: $0.t, bodies: [moved($0.joints, scale: 1, dx: 0.36), $0.joints]) }
    check(sameFrames(PersonPicker.pick(sameSize, aspect: aspect), golfer.frames), "of two people the same size swinging, the one in the middle is the golfer")

    // Nobody swings: fall back to the biggest person near the middle of the picture.
    let nearby = moved(still, scale: 1.3, dx: 0.1)
    let waiting = golfer.frames.prefix(60).map { CrowdFrame(t: $0.t, bodies: [still, nearby]) }
    let chosen = PersonPicker.pick(Array(waiting), aspect: aspect)
    check(chosen.count == 60 && chosen[0].joints["nose"]?.x == nearby["nose"]?.x, "with nobody swinging, the biggest person near the middle is chosen")
    let atTheEdge = golfer.frames.prefix(60).map { CrowdFrame(t: $0.t, bodies: [still, bystander]) }
    let middleOne = PersonPicker.pick(Array(atTheEdge), aspect: aspect)
    check(middleOne.count == 60 && middleOne[0].joints["nose"]?.x == still["nose"]?.x, "and a bigger person at the edge of the picture is not")

    // For one frame at the top the tracker reports the golfer as two bodies, and from then on
    // the golfer is nearest the second one: the swing used to be cut in half at that frame.
    let cut = golfer.frames.firstIndex { $0.t >= truth.top } ?? golfer.frames.count / 2
    var doubled: [CrowdFrame] = []
    for (i, frame) in golfer.frames.enumerated() {
        if i < cut {
            doubled.append(CrowdFrame(t: frame.t, bodies: [bystander, frame.joints]))
        } else if i == cut {
            doubled.append(CrowdFrame(t: frame.t, bodies: [bystander, moved(frame.joints, scale: 1, dx: 0.03), moved(frame.joints, scale: 1, dx: -0.08)]))
        } else {
            doubled.append(CrowdFrame(t: frame.t, bodies: [bystander, moved(frame.joints, scale: 1, dx: -0.06)]))
        }
    }
    let whole = PersonPicker.pick(doubled, aspect: aspect)
    check(whole.count == golfer.frames.count, "a golfer seen double for one frame should stay one person (got \(whole.count) of \(golfer.frames.count) frames)")
    let wholeTempo = SwingAnalyzer(track: PoseTrack(aspect: aspect, frames: whole), leftHanded: false).analyze().tempoRatio
    check(wholeTempo != nil && abs((wholeTempo ?? 0) - truth.tempo) < 0.6, "and the whole swing should still be measured (tempo \(wholeTempo.map { String(format: "%.2f", $0) } ?? "none") against \(String(format: "%.2f", truth.tempo)))")
    // Two people standing side by side all the way through are never joined.
    let pair = golfer.frames.map { CrowdFrame(t: $0.t, bodies: [moved($0.joints, scale: 1, dx: 0.12), $0.joints]) }
    check(PersonPicker.pick(pair, aspect: aspect).count == golfer.frames.count, "two people side by side stay two people")

    // The live camera can't wait for the whole clip. It keeps to one person: the one in the
    // middle to begin with, then the same one, even beside a bigger neighbour.
    func liveRun(_ frames: [CrowdFrame], midSwing: Bool = false) -> (out: [[String: JointPoint]?], changes: Int) {
        var follower = LiveFollower()
        var out: [[String: JointPoint]?] = []
        for frame in frames { out.append(follower.follow(frame.bodies, t: frame.t, aspect: aspect, midSwing: midSwing)) }
        return (out, follower.changes)
    }
    func isGolfer(_ got: [String: JointPoint]?, _ frame: PoseFrame) -> Bool {
        guard let a = got?["leftWrist"], let b = frame.joints["leftWrist"] else { return false }
        return a.x == b.x && a.y == b.y
    }
    // A bigger neighbour swinging in the next bay, off to the side.
    let neighbour = golfer.frames.map { moved($0.joints, scale: 1.2, dx: 0.32) }
    let bays = golfer.frames.enumerated().map { i, f in CrowdFrame(t: f.t, bodies: [neighbour[(i + 40) % neighbour.count], f.joints]) }
    let followedBays = liveRun(bays)
    let kept = zip(followedBays.out, golfer.frames).filter { isGolfer($0, $1) }.count
    check(kept == golfer.frames.count, "live: the person in the middle is followed all the way, not the bigger neighbour (\(kept) of \(golfer.frames.count) pictures)")
    check(followedBays.changes == 0, "live: and the choice never moves")

    // The golfer drops out of every fifth picture: nobody else is taken in their place.
    let gappy = golfer.frames.enumerated().map { i, f in CrowdFrame(t: f.t, bodies: i % 5 == 2 ? [neighbour[i]] : [neighbour[i], f.joints]) }
    let followedGappy = liveRun(gappy)
    var wrongPerson = 0, missing = 0
    for (i, got) in followedGappy.out.enumerated() {
        if i % 5 == 2 { if got != nil { wrongPerson += 1 } } else if !isGolfer(got, golfer.frames[i]) { missing += 1 }
    }
    check(wrongPerson == 0 && missing == 0, "live: a golfer lost for a picture is waited for (\(wrongPerson) pictures of the neighbour, \(missing) missed)")

    // The camera settles on a neighbour, then the golfer walks into the middle: after two
    // seconds the choice moves to them, but not while a swing is under way.
    var late: [CrowdFrame] = []
    for i in 0..<300 {
        let t = Double(i) / 20
        late.append(CrowdFrame(t: t, bodies: t < 2 ? [bystander] : [bystander, still]))
    }
    let followedLate = liveRun(late)
    let firstOnGolfer = followedLate.out.firstIndex { $0?["nose"]?.x == still["nose"]?.x }.map { late[$0].t }
    check(followedLate.changes == 1 && (firstOnGolfer ?? 0) >= 3.9 && (firstOnGolfer ?? 99) <= 4.2,
          "live: a better-placed golfer is taken up after two seconds (at \(firstOnGolfer.map { String(format: "%.1f", $0) } ?? "never") s)")
    check(liveRun(late, midSwing: true).changes == 0, "live: but never in mid-swing")

    // The followed person walks away for good: after a wait, whoever is left is followed.
    var gone: [CrowdFrame] = []
    for i in 0..<120 {
        let t = Double(i) / 20
        gone.append(CrowdFrame(t: t, bodies: t < 2 ? [still, bystander] : [bystander]))
    }
    let followedGone = liveRun(gone)
    let firstOnOther = followedGone.out.firstIndex { $0?["nose"]?.x == bystander["nose"]?.x }.map { gone[$0].t }
    check((firstOnOther ?? 0) > 3.4 && (firstOnOther ?? 99) < 3.7, "live: when the golfer leaves, the next person is taken up after a wait (at \(firstOnOther.map { String(format: "%.1f", $0) } ?? "never") s)")
    var nobody = LiveFollower()
    check(nobody.follow([], t: 0, aspect: aspect) == nil, "live: an empty picture gives nobody")

    // Standing still (over the ball) against moving about (between shots). Positions in picture heights.
    var address = Stillness()
    var stillAt: Double?
    for i in 0..<60 {
        let t = Double(i) / 20
        // A golfer over the ball: the hips wander by a couple of percent of torso length.
        let wobble = 0.004 * sin(Double(i))
        if address.update(x: 0.28 + wobble, y: 0.55 - wobble, torso: 0.2, t: t), stillAt == nil { stillAt = t }
    }
    check((stillAt ?? 0) >= 1.5 && (stillAt ?? 99) < 1.7, "still: a golfer over the ball counts as standing still after a second and a half (at \(stillAt.map { String(format: "%.2f", $0) } ?? "never") s)")
    var walking = Stillness()
    var everStill = false
    for i in 0..<60 {
        let t = Double(i) / 20
        // Walking across the picture: a torso length every two seconds.
        if walking.update(x: 0.1 + 0.1 * t, y: 0.55, torso: 0.2, t: t) { everStill = true }
    }
    check(!everStill, "still: somebody walking across the picture never does")
    var stepIn = Stillness()
    var afterStep: [Bool] = []
    for i in 0..<80 {
        let t = Double(i) / 20
        // Still for two seconds, one step to the ball (half a torso), then still again.
        afterStep.append(stepIn.update(x: t < 2 ? 0.2 : 0.3, y: 0.55, torso: 0.2, t: t))
    }
    check(afterStep[39] && !afterStep[40] && !afterStep[60] && afterStep[75],
          "still: stepping up to the ball counts as moving, and standing still starts again from there")

    // One person alone comes through untouched, and an empty clip gives nothing.
    let alone = golfer.frames.map { CrowdFrame(t: $0.t, bodies: [$0.joints]) }
    check(sameFrames(PersonPicker.pick(alone, aspect: aspect), golfer.frames), "one person alone should be passed through unchanged")
    check(PersonPicker.pick([], aspect: aspect).isEmpty, "an empty clip gives no frames")
    print("golfer chosen in \(picked.count) of \(crowd.count) frames with a bigger bystander present")
}

print("\n== Range mode: spotting a swing from the hands ==")
do {
    /// Hand height through a made-up session: 0 at the hips, 1 at the shoulders.
    func reading(_ height: Double) -> SwingSpotter.Reading {
        SwingSpotter.Reading(low: height < SwingSpotter.lowAboveHips, high: height > 1 - SwingSpotter.highBelowShoulders,
                             height: height, torso: 0.2, hipsY: 0.6, hipsX: 0.5)
    }
    /// A swing as the tracker sees the hands: at address until `start`, up in `back` seconds,
    /// down in `down` to `bottom`, up again in 0.3 s and held there.
    func swing(_ t: Double, start: Double, back: Double = 0.8, down: Double = 0.25, bottom: Double = -0.1) -> Double {
        let top = start + back, impact = top + down
        if t < start { return -0.1 }
        if t < top { return -0.1 + 1.6 * (t - start) / back }
        if t < impact { return 1.5 - (1.5 - bottom) * (t - top) / down }
        if t < impact + 0.3 { return bottom + (1.5 - bottom) * (t - impact) / 0.3 }
        return 1.5
    }
    /// Runs heights through the spotter at `rate` pictures a second; nil heights are pictures with nobody readable.
    func run(seconds: Double, rate: Double = 20, _ height: (Double) -> Double?) -> (swings: [(SwingSpotter.Swing, at: Double)], spotter: SwingSpotter) {
        var spotter = SwingSpotter()
        var swings: [(SwingSpotter.Swing, at: Double)] = []
        for i in 0..<Int(seconds * rate) {
            let t = Double(i) / rate
            if let s = spotter.step(height(t).map(reading), t: t) { swings.append((s, at: t)) }
        }
        return (swings, spotter)
    }

    for rate in [15.0, 20.0, 30.0] {
        let r = run(seconds: 6, rate: rate) { swing($0, start: 2) }
        let s = r.swings.first
        // Hands pass 0.7 of the way to the shoulders 0.4 s into the backswing; impact is at 3.05 s.
        check(r.swings.count == 1 && abs((s?.0.firstHigh ?? 0) - 2.43) < 0.08 && abs((s?.0.impact ?? 0) - 3.0) < 0.1
              && abs((s?.at ?? 0) - ((s?.0.impact ?? 0) + SwingSpotter.afterImpact)) < 0.08,
              "spot: an ordinary swing is seen once at \(Int(rate)) pictures a second, and handed over when the follow-through is in the clip")
    }
    let shallow = run(seconds: 6) { swing($0, start: 2, bottom: 0.2) }
    check(shallow.swings.count == 1, "spot: hands the tracker never sees get down to hip height at impact still count")
    let slip = run(seconds: 8) { t in abs(t - 1.0) < 0.01 ? 1.4 : swing(t, start: 4) }
    check(slip.swings.count == 1 && (slip.swings.first?.0.impact ?? 0) > 4.8,
          "spot: one picture with the wrists in the wrong place is not a swing, and the real one after it is still seen")
    // A phone that only manages ten pictures a second sees a quick backswing's hands up twice.
    let sparse = run(seconds: 6, rate: 10) { t in t < 2.35 ? -0.1 : (t < 2.55 ? 1.2 : (t < 2.65 ? 0 : 1.5)) }
    check(sparse.swings.count == 1 && abs((sparse.swings.first?.0.impact ?? 0) - 2.6) < 0.01,
          "spot: at ten pictures a second, two pictures with the hands up before they come down are enough")
    let sparseSlip = run(seconds: 8, rate: 10) { t in abs(t - 1.0) < 0.01 ? 1.4 : swing(t, start: 4) }
    check(sparseSlip.swings.count == 1 && (sparseSlip.swings.first?.0.impact ?? 0) > 4.8,
          "spot: at ten pictures a second, one picture with the wrists in the wrong place is still not a swing")
    let twoSlips = run(seconds: 8) { t in t > 0.99 && t < 1.11 ? 1.4 : swing(t, start: 4) }
    check(twoSlips.swings.count == 1 && (twoSlips.swings.first?.0.impact ?? 0) > 4.8,
          "spot: at twenty pictures a second, three in a row with the wrists in the wrong place are not a swing")
    let glitchAtTop = run(seconds: 6, rate: 30) { t in abs(t - 2.7) < 0.01 ? 0.1 : swing(t, start: 2) }
    check(glitchAtTop.swings.count == 1, "spot: wrists lost for a picture at the top still give one swing")
    let lowered = run(seconds: 8) { t in t < 2 ? -0.1 : (t < 3 ? 1.5 : max(-0.1, 1.5 - 1.6 * (t - 3))) }
    check(lowered.swings.isEmpty && lowered.spotter.handsUpNoSwing == 1, "spot: lowering the club slowly is not a swing")
    let chop = run(seconds: 8) { t in t < 2 ? -0.1 : (t < 2.6 ? 1.5 : -0.1) }
    check(chop.swings.isEmpty && chop.spotter.handsUpNoSwing == 1, "spot: hands that drop and stay down (no follow-through) are not a swing")
    let resting = run(seconds: 14) { t in t < 2 ? -0.1 : (t < 11 ? 1.5 : -0.1) }
    check(resting.swings.isEmpty, "spot: a club rested on the shoulder and then dropped is not a swing")
    let blurred = run(seconds: 6) { t in (t > 3.02 && t < 3.2) ? nil : swing(t, start: 2) }
    check(blurred.swings.count == 1, "spot: wrists lost in the blur after impact don't lose the swing")
    let slowMotion = run(seconds: 12) { t in swing(t, start: 2, back: 3.2, down: 1.0) }
    check(slowMotion.swings.isEmpty, "spot: a slow rehearsal (a second to come down) is not a swing")
    let twice = run(seconds: 14) { t in t < 7 ? swing(t, start: 2) : (t < 8 ? -0.1 : swing(t, start: 9)) }
    check(twice.swings.count == 2, "spot: two swings in a row are both seen")

    var mid = SwingSpotter()
    var states: [Bool] = []
    for i in 0..<120 {
        let t = Double(i) / 20
        _ = mid.step(reading(swing(t, start: 2)), t: t)
        states.append(mid.midSwing)
    }
    // Address until 2 s, hands high from about 2.45 s, impact near 3.05 s, handed over 1.2 s later.
    check(!states[30] && states[52] && states[70] && !states[100], "spot: counts as mid-swing from the hands going up until the swing is handed over")
    mid = SwingSpotter()
    for i in 0..<52 { _ = mid.step(reading(swing(Double(i) / 20, start: 2)), t: Double(i) / 20) }
    mid.reset()
    check(!mid.midSwing && mid.phase == .waiting, "spot: starting again forgets raised hands")

    // Reading the hands from a tracked body.
    func body(hands: Double?, scale: Double = 1) -> [String: JointPoint] {
        func p(_ x: Double, _ y: Double) -> JointPoint { JointPoint(x: 0.5 + x * scale, y: 0.5 + (y - 0.5) * scale, c: 0.9) }
        var joints = ["leftShoulder": p(-0.05, 0.3), "rightShoulder": p(0.05, 0.3), "leftHip": p(-0.04, 0.5), "rightHip": p(0.04, 0.5)]
        if let hands { joints["leftWrist"] = p(0, hands); joints["rightWrist"] = p(0.01, hands) }
        return joints
    }
    let atAddress = SwingSpotter.reading(body(hands: 0.52))
    let atTop = SwingSpotter.reading(body(hands: 0.28))
    check(atAddress?.low == true && atAddress?.high == false && abs((atAddress?.height ?? 9) + 0.1) < 0.01,
          "spot: hands just below the hips read as low")
    check(atTop?.high == true && atTop?.low == false && abs((atTop?.height ?? 9) - 1.1) < 0.01, "spot: hands above the shoulders read as high")
    check(SwingSpotter.reading(body(hands: nil)) == nil && SwingSpotter.reading(nil) == nil, "spot: no wrists, or nobody, gives no reading")
    check(SwingSpotter.reading(body(hands: 0.52, scale: 0.2)) == nil, "spot: a body too far away to judge gives no reading")
}

print("\n== Setting up the phone: framing and lean ==")
do {
    /// A standing figure: head at `top`, ankles at `bottom`, centred on `x`.
    func figure(top: Double, bottom: Double, x: Double = 0.5) -> PoseFrame {
        let h = bottom - top
        func p(_ dx: Double, _ share: Double) -> JointPoint { JointPoint(x: x + dx * h, y: top + share * h, c: 0.9) }
        return PoseFrame(t: 0, joints: [
            "nose": p(0, 0), "neck": p(0, 0.1), "leftShoulder": p(-0.1, 0.15), "rightShoulder": p(0.1, 0.15),
            "leftHip": p(-0.07, 0.5), "rightHip": p(0.07, 0.5), "leftAnkle": p(-0.08, 1), "rightAnkle": p(0.08, 1)
        ])
    }
    check(SetupGuide.framing(nil) == .nobody, "no body should read as nobody")
    check(SetupGuide.framing(figure(top: 0.2, bottom: 0.9)) == .good, "a well-placed golfer should be good")
    check(SetupGuide.framing(figure(top: 0.2, bottom: 0.99)) == .cutOff, "feet out of the picture should be cut off")
    check(SetupGuide.framing(figure(top: 0.02, bottom: 0.7)) == .cutOff, "head at the very top should be cut off")
    check(SetupGuide.framing(figure(top: 0.4, bottom: 0.7)) == .tooFar, "a small golfer should be too far")
    check(SetupGuide.framing(figure(top: 0.07, bottom: 0.95)) == .tooClose, "no headroom should be too close")
    check(SetupGuide.framing(figure(top: 0.2, bottom: 0.9, x: 0.15)) == .offCentre, "a golfer at the edge should be off centre")
    var noFeet = figure(top: 0.2, bottom: 0.9)
    noFeet.joints["leftAnkle"] = nil
    check(SetupGuide.framing(noFeet) == .cutOff, "a missing ankle should be cut off")
    check(SetupGuide.message(for: .good) == nil && SetupGuide.message(for: .tooFar) != nil, "only problems get a message")

    let upright = SetupGuide.lean(gravityX: 0, gravityY: -1, gravityZ: 0)
    check(abs(upright.side) < 0.01 && abs(upright.back) < 0.01, "an upright phone has no lean")
    let rolled = SetupGuide.lean(gravityX: sin(5 * .pi / 180), gravityY: -cos(5 * .pi / 180), gravityZ: 0)
    check(abs(rolled.side - 5) < 0.01 && abs(rolled.back) < 0.01, "five degrees to the right, got \(rolled)")
    let tipped = SetupGuide.lean(gravityX: 0, gravityY: -cos(30 * .pi / 180), gravityZ: -sin(30 * .pi / 180))
    check(abs(tipped.back - 30) < 0.01 && abs(tipped.side) < 0.01, "thirty degrees back, got \(tipped)")
    check(SetupGuide.message(side: 1, back: 5) == nil, "a nearly upright phone needs no message")
    check(SetupGuide.message(side: -5, back: 0)?.contains("5°") == true, "a leaning phone is told how far")
    check(SetupGuide.message(side: 0, back: 30)?.contains("back") == true, "a tipped phone is told which way")
    print("framing and lean checks done")
}

print("\n== Range mode: saying the setup aloud, and looking after the phone ==")
do {
    /// Feeds the minder twice a second, as the screen does, and returns what it said and when.
    func play(_ minder: inout RangeMinder, from start: Double, seconds: Double, _ look: (Double) -> RangeMinder.Look) -> [(Double, String)] {
        var said: [(Double, String)] = []
        var t = start
        while t < start + seconds {
            if let line = minder.step(look(t), t: t) { said.append((t, line)) }
            t += 0.5
        }
        return said
    }
    let mat = (x: 0.5, y: 0.6)
    func standing(_ framing: SetupGuide.Framing, steady: Bool = true, leaning: Bool = false, lightOK: Bool = true, busy: Bool = false) -> RangeMinder.Look {
        RangeMinder.Look(framing: framing, spot: mat, steady: steady, leaning: leaning, lightOK: lightOK, cameraLive: true, busy: busy)
    }

    // Propped well: "Ready" once, about two seconds after the golfer comes to rest, then silence.
    var minder = RangeMinder()
    var said = play(&minder, from: 0, seconds: 120) { _ in standing(.good) }
    check(said.count == 1 && said[0].1.hasPrefix("Ready") && said[0].0 >= 2 && said[0].0 <= 3, "a good setup says Ready once (\(said))")

    // Feet out of the picture: said after three seconds, once more forty seconds on, then dropped.
    minder = RangeMinder()
    said = play(&minder, from: 0, seconds: 300) { _ in standing(.cutOff) }
    check(said.count == 2 && said[0].1.contains("head to feet") && said[0].0 >= 3 && said[0].0 < 4 && said[1].0 - said[0].0 >= 40,
          "a golfer who stays cut off is told twice and then left alone (\(said.map { $0.0 }))")
    // Fixed: one "That's better", and the session is not announced as ready twice.
    said = play(&minder, from: 300, seconds: 60) { _ in standing(.good) }
    check(said.count == 1 && said[0].1 == "Ready. I can see all of you.", "the first all-clear is the Ready line (\(said))")
    said = play(&minder, from: 360, seconds: 10) { _ in standing(.tooFar) } + play(&minder, from: 370, seconds: 30) { _ in standing(.good) }
    check(said.count == 2 && said[0].1.contains("closer") && said[1].1 == "That's better. Ready.", "a later problem, once fixed, gets That's better (\(said.map { $0.1 }))")

    // Nobody talks to a golfer who isn't standing at the mat.
    minder = RangeMinder()
    said = play(&minder, from: 0, seconds: 60) { _ in RangeMinder.Look(framing: .nobody, spot: nil) }
    check(said.isEmpty, "an empty picture says nothing")
    said = play(&minder, from: 60, seconds: 8) { t in        // walking away from the phone, too close all the way
        RangeMinder.Look(framing: .tooClose, spot: (x: 0.5, y: 0.95 - (t - 60) * 0.05))
    }
    check(said.isEmpty, "a golfer walking to the mat is not told they are too close (\(said))")
    said = play(&minder, from: 68, seconds: 32) { _ in RangeMinder.Look(framing: .cutOff, spot: nil) }
    check(said.isEmpty, "someone right at the phone, hips out of sight, is left alone")
    said = play(&minder, from: 100, seconds: 20) { t in      // the phone carried about: everything jumps
        RangeMinder.Look(framing: .good, spot: (x: 0.3 + 0.4 * Double(Int(t) % 2), y: 0.6), steady: false)
    }
    check(said.isEmpty, "a phone being carried says nothing")

    // A swing or a bend to tee a ball is over before three seconds are up.
    minder = RangeMinder()
    _ = play(&minder, from: 0, seconds: 10) { _ in standing(.good) }
    said = play(&minder, from: 10, seconds: 120) { t in standing(Int(t) % 10 < 2 ? .cutOff : .good) }
    check(said.isEmpty, "two seconds out of the picture every ten is not worth a word (\(said))")
    // Nothing talks over a result.
    said = play(&minder, from: 130, seconds: 30) { _ in standing(.cutOff, busy: true) }
    check(said.isEmpty, "silent while a swing is being measured or read out")
    said = play(&minder, from: 160, seconds: 10) { _ in standing(.cutOff) }
    check(said.count == 1 && said[0].0 >= 163, "and the three seconds start again afterwards (\(said.map { $0.0 }))")

    // The phone's own problems: a wobble passes, a phone that keeps moving or leans is mentioned.
    minder = RangeMinder()
    said = play(&minder, from: 0, seconds: 6) { _ in standing(.good, steady: false) } + play(&minder, from: 6, seconds: 20) { _ in standing(.good) }
    check(said.count == 1 && said[0].1.hasPrefix("Ready"), "a phone that wobbles for a few seconds is not mentioned (\(said.map { $0.1 }))")
    said = play(&minder, from: 30, seconds: 20) { _ in standing(.good, steady: false) }
    check(said.count == 1 && said[0].1.contains("moving") && said[0].0 >= 38, "a phone that keeps moving is (\(said))")
    minder = RangeMinder()
    said = play(&minder, from: 0, seconds: 20) { _ in standing(.good, leaning: true) }
    check(said.count == 1 && said[0].1.contains("upright") && minder.lastSaid == "leaning", "a leaning phone is mentioned (\(said.map { $0.1 }))")
    // Dim light is a remark, not a reason to hold back Ready.
    minder = RangeMinder()
    said = play(&minder, from: 0, seconds: 60) { _ in standing(.good, lightOK: false) }
    check(said.count == 2 && said[0].1.hasPrefix("Ready") && said[1].1.contains("dim"), "dim light is said once, after Ready (\(said.map { $0.1 }))")
    for problem in [RangeMinder.Problem.cutOff, .tooFar, .tooClose, .offCentre, .moving, .leaning] {
        let words = problem.spoken.lowercased().split { !$0.isLetter }.map(String.init)
        check(!words.contains("left") && !words.contains("right"), "a spoken setup line must not name a side: \(problem.spoken)")
    }

    // Heat: drop to normal speed once when the phone gets hot, and say so once.
    var care = PhoneCare()
    check(care.step(heat: .warm, battery: 0.8, charging: false, fps: 240) == PhoneCare.Advice(), "a warm phone is left alone")
    let hot = care.step(heat: .hot, battery: 0.8, charging: false, fps: 240)
    check(hot.fps == 60 && hot.say?.contains("hot") == true, "a hot phone drops to 60 pictures a second")
    check(care.step(heat: .hot, battery: 0.8, charging: false, fps: 60) == PhoneCare.Advice(), "and is not told again")
    let tooHot = care.step(heat: .tooHot, battery: 0.8, charging: false, fps: 60)
    check(tooHot.say?.contains("shade") == true && tooHot.fps == nil, "too hot is said once")
    check(care.step(heat: .tooHot, battery: 0.8, charging: false, fps: 60).say == nil, "and only once")
    care = PhoneCare()
    check(care.step(heat: .hot, battery: nil, charging: false, fps: 60) == PhoneCare.Advice(), "already at normal speed: nothing to do when hot")
    check(care.step(heat: .tooHot, battery: nil, charging: false, fps: 240).fps == 60, "straight to too hot still slows the recording")
    // Battery: 20 and 10 percent, once each, and never while charging.
    care = PhoneCare()
    check(care.step(heat: .fine, battery: 0.21, charging: false, fps: 240).say == nil, "21 percent is fine")
    check(care.step(heat: .fine, battery: 0.20, charging: false, fps: 240).say == "Battery at 20 percent.", "20 percent is said")
    check(care.step(heat: .fine, battery: 0.15, charging: false, fps: 240).say == nil, "once")
    check(care.step(heat: .fine, battery: 0.10, charging: false, fps: 240).say == "Battery at 10 percent.", "10 percent is said")
    check(care.step(heat: .fine, battery: 0.05, charging: false, fps: 240).say == nil, "once")
    care = PhoneCare()
    check(care.step(heat: .fine, battery: 0.08, charging: true, fps: 240).say == nil, "a phone on charge is not mentioned")
    check(care.step(heat: .fine, battery: 0.08, charging: false, fps: 240).say == "Battery at 10 percent."
          && care.step(heat: .fine, battery: 0.08, charging: false, fps: 240).say == nil, "starting under 10 percent says 10 and not 20 as well")
    care = PhoneCare()
    check(care.step(heat: .fine, battery: 0.8, charging: false, fps: 240, freeGB: 5).say == nil, "5 GB free is fine")
    check(care.step(heat: .fine, battery: 0.8, charging: false, fps: 240, freeGB: 1.5).say?.contains("nearly full") == true
          && care.step(heat: .fine, battery: 0.8, charging: false, fps: 240, freeGB: 1.0).say == nil, "a nearly full phone is mentioned once")
    print("spoken setup and phone care checks done")

    // A session that looks after itself when the golfer walks off.
    /// Twice a second from `start`; returns what happened and when.
    func run(_ rest: inout SessionRest, from start: Double, seconds: Double, inView: (Double) -> Bool, swinging: (Double) -> Bool = { _ in false }) -> [(Double, SessionRest.Action)] {
        var out: [(Double, SessionRest.Action)] = []
        var t = start
        while t < start + seconds {
            if let action = rest.step(someoneInView: inView(t), swinging: swinging(t), t: t) { out.append((t, action)) }
            t += 0.5
        }
        return out
    }
    var rest = SessionRest()
    var events = run(&rest, from: 0, seconds: 3600, inView: { _ in true }, swinging: { Int($0) % 60 < 5 })
    check(events.isEmpty, "an hour of hitting a ball a minute is never interrupted (\(events))")
    // Off for a bucket of balls: rests after three minutes, wakes the moment somebody is back.
    events = run(&rest, from: 3600, seconds: 300, inView: { _ in false }) + run(&rest, from: 3900, seconds: 60, inView: { _ in true })
    check(events.count == 2 && events[0].1 == .rest && abs(events[0].0 - 3780) <= 1 && events[1].1 == .wake && events[1].0 == 3900,
          "five minutes away rests and then wakes (\(events))")
    // Gone for good: over after fifteen minutes with nobody there, and said only once.
    events = run(&rest, from: 3960, seconds: 1800, inView: { _ in false })
    check(events.count == 2 && events[0].1 == .rest && events[1].1 == .end && abs(events[1].0 - (3960 + 900)) <= 1, "fifteen minutes away ends the session (\(events))")
    check(run(&rest, from: 6000, seconds: 600, inView: { _ in true }).isEmpty, "an ended session does nothing more")
    // A neighbour who stays in the picture can't keep it going for ever.
    rest = SessionRest()
    events = run(&rest, from: 0, seconds: 3600, inView: { _ in true })
    check(events.count == 1 && events[0].1 == .end && abs(events[0].0 - 2700) <= 1, "nobody swinging for forty-five minutes ends it even with someone in view (\(events))")
    // A phone opened and abandoned.
    rest = SessionRest()
    events = run(&rest, from: 0, seconds: 1200, inView: { _ in false })
    check(events.map { $0.1 } == [.rest, .end], "a session nobody ever stepped into rests and ends (\(events))")
    // A call, a message, the lock button: the app is away and nothing counts the minutes. The
    // golfer coming back to it must not find the session resting, or over.
    rest = SessionRest()
    events = run(&rest, from: 0, seconds: 60, inView: { _ in true }, swinging: { $0 < 5 })
        + run(&rest, from: 60 + 20 * 60, seconds: 120, inView: { _ in false })
    check(events.isEmpty, "twenty minutes in another app is not twenty minutes away (\(events))")
    events = run(&rest, from: 60 + 20 * 60 + 120, seconds: 120, inView: { _ in false })
    check(events.count == 1 && events[0].1 == .rest, "the three minutes are counted from the time actually watched (\(events))")
    // After a rest, whoever steps back in hears Ready again.
    minder = RangeMinder()
    _ = play(&minder, from: 0, seconds: 10) { _ in standing(.good) }
    minder.rested()
    said = play(&minder, from: 10, seconds: 10) { _ in standing(.good) }
    check(said.count == 1 && said[0].1.hasPrefix("Ready"), "Ready is said again after a rest (\(said))")

    // The summary in one breath.
    func swing(hips: Double) -> SwingMetrics {
        var m = SwingMetrics(); m.impactTime = 1; m.tempoRatio = 3.2; m.hipDriftPct = hips; return m
    }
    let hipsSession = SessionSummary.make(swings: [24, 25, 3, 26, 23, 24].map { swing(hips: $0) })
    print("spoken summary: \(hipsSession.spoken)")
    check(hipsSession.spoken.hasPrefix("Session over. 6 swings. ") && hipsSession.spoken.contains("5 of 6"), "the spoken summary gives the count and the headline")
    check(SessionSummary.make(swings: [swing(hips: 2)]).spoken == "Session over. 1 swing.", "one swing has nothing to sum up")
    check(SessionSummary.make(swings: []).spoken == "Session over. 0 swings.", "an empty session says so")
    check(!hipsSession.spoken.lowercased().contains(" left ") && !hipsSession.spoken.lowercased().contains(" right "), "the spoken summary names no side")

    // Old videos: only when chosen, never one the golfer annotated.
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func due(_ daysOld: Double, keep: Int, video: Bool = true, measured: Bool = true, notes: Bool = false, drawings: Bool = false) -> Bool {
        VideoKeeping.isDue(recorded: now.addingTimeInterval(-daysOld * 86_400), now: now, keepDays: keep, hasVideo: video, measured: measured, hasNotes: notes, hasDrawings: drawings)
    }
    check(!due(400, keep: 30, measured: false), "a swing saved for replay only keeps its video: it is all there is of it")
    check(!due(400, keep: 0), "kept for ever unless a period is chosen")
    check(due(31, keep: 30) && !due(29, keep: 30) && !due(31, keep: 90) && due(91, keep: 90), "a video is due once it is older than the period")
    check(!due(400, keep: 30, notes: true) && !due(400, keep: 30, drawings: true) && !due(400, keep: 30, video: false), "notes, drawings or no video: left alone")
    check(VideoKeeping.choices.first == 0 && VideoKeeping.title(days: 0) == "For ever", "the first choice keeps everything")
    // The phone's clock can be wrong, so a video is only removed when it was already due on an earlier day.
    let firstLook = VideoKeeping.decide(anyDue: true, firstSeenDue: nil, today: "2026-12-17")
    check(!firstLook.remove && firstLook.remember == "2026-12-17", "the first day a video looks old enough, it is only noted")
    let sameDay = VideoKeeping.decide(anyDue: true, firstSeenDue: "2026-12-17", today: "2026-12-17")
    check(!sameDay.remove && sameDay.remember == "2026-12-17", "opening the app again the same day removes nothing")
    let nextDay = VideoKeeping.decide(anyDue: true, firstSeenDue: "2026-12-17", today: "2026-12-18")
    check(nextDay.remove && nextDay.remember == nil, "still due on a later day: removed, and the next batch waits its own day")
    let clockBack = VideoKeeping.decide(anyDue: false, firstSeenDue: "2027-03-01", today: "2026-12-18")
    check(!clockBack.remove && clockBack.remember == nil, "a clock set ahead and put back: nothing is due any more, nothing removed, nothing remembered")
    let fromTheFuture = VideoKeeping.decide(anyDue: true, firstSeenDue: "2027-03-01", today: "2026-12-18")
    check(!fromTheFuture.remove && fromTheFuture.remember == "2026-12-18", "a note from a day that has not come yet is not trusted: the wait starts again")
    check(VideoKeeping.dayKey(Date(timeIntervalSince1970: 1_800_000_000), calendar: { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()) == "2027-01-15",
          "days are written so that they sort in order")
    check(Clubs.all == WatchClubs.all && Clubs.all.contains("7 Iron"), "the watch offers the same clubs as the phone")
    check(Clubs.spoken("PW") == "Pitching wedge" && Clubs.spoken("7 Iron") == "7 Iron"
          && Clubs.all.allSatisfy { !Clubs.spoken($0).isEmpty && Clubs.spoken($0).count > 2 },
          "a club changed from the wrist is said by name, not as letters")
    print("resting, summary, video keeping and club list checks done")
}

print("\n== Drawing body lines into a stored video frame ==")
do {
    func near(_ p: (x: Double, y: Double)?, _ x: Double, _ y: Double) -> Bool {
        guard let p else { return false }
        return abs(p.x - x) < 1e-6 && abs(p.y - y) < 1e-6
    }
    // A clip stored the right way up.
    let plain = OverlayGeometry(width: 1920, height: 1080)
    check(near(plain.stored(x: 0, y: 0), 0, 0) && near(plain.stored(x: 1, y: 1), 1920, 1080), "an upright clip maps straight across")
    check(plain.uprightSize.width == 1920 && plain.uprightSize.height == 1080, "upright size of a plain clip")

    // A portrait phone clip: stored lying on its side, turned a quarter turn for viewing.
    let portrait = OverlayGeometry(width: 1920, height: 1080, a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
    check(portrait.uprightSize.width == 1080 && portrait.uprightSize.height == 1920, "a portrait clip is tall once upright")
    check(near(portrait.stored(x: 0, y: 0), 0, 1080), "top-left of the upright picture is bottom-left of the stored frame")
    check(near(portrait.stored(x: 1, y: 0), 0, 0), "top-right of the upright picture is top-left of the stored frame")
    check(near(portrait.stored(x: 0.5, y: 0.5), 960, 540), "the middle stays the middle")
    check(near(portrait.stored(x: 0, y: 1), 1920, 1080), "bottom-left of the upright picture is bottom-right of the stored frame")

    // The same turn written without the shift some files leave out, and an upside-down clip.
    let unshifted = OverlayGeometry(width: 1920, height: 1080, a: 0, b: 1, c: -1, d: 0)
    check(near(unshifted.stored(x: 0, y: 0), 0, 1080), "a missing shift makes no difference")
    let flipped = OverlayGeometry(width: 1920, height: 1080, a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080)
    check(near(flipped.stored(x: 0, y: 0), 1920, 1080), "an upside-down clip maps corner to opposite corner")
    check(OverlayGeometry(width: 100, height: 100, a: 0, b: 0, c: 0, d: 0).stored(x: 0, y: 0) == nil, "a broken turn gives nothing rather than a wrong place")
    print("stored-frame mapping checks done")
}

print("\n== My miss, over the top and tempo in four parts ==")
do {
    // The pause at the top: a swing that holds still for 0.2 s reads about 0.2 s longer.
    func analyse(_ configure: (inout SyntheticSwing) -> Void) -> SwingMetrics {
        var g = SyntheticSwing()
        configure(&g)
        return SwingAnalyzer(track: g.make().track, leftHanded: false, faceOn: g.faceOn).analyze()
    }
    let plain = analyse { _ in }
    let held = analyse { $0.topPause = 0.2 }
    print("pause at the top: \(fmt(plain.topPauseDuration ?? -1)) s without a hold, \(fmt(held.topPauseDuration ?? -1)) s with a 0.2 s hold")
    check(plain.topPauseDuration != nil && held.topPauseDuration != nil, "the pause at the top should be measured")
    if let a = plain.topPauseDuration, let b = held.topPauseDuration {
        check(a > 0.03 && a < 0.4, "a flowing swing still spends a moment near the top, got \(fmt(a))")
        check(abs((b - a) - 0.2) < 0.06, "a 0.2 s hold should add about 0.2 s, added \(fmt(b - a))")
    }
    if let t = held.tempoRatio { check(abs(t - 1.0 / 0.4) < 0.5, "with a hold, half of it counts to each side: expected about 2.5, got \(fmt(t))") }
    check(plain.tempoParts.map { $0.name } == ["Tempo", "Backswing", "Pause at the top", "Downswing"], "tempo should come in four parts")
    check(plain.topPauseDescription?.contains("tour players") == true, "the pause should be put next to the professionals' range")
    let slow = analyse { $0.fps = 30; $0.timeScale = 8 }
    if let part = slow.tempoParts.first(where: { $0.name == "Pause at the top" }) {
        check(part.value.contains("% of the swing"), "slow motion shows the pause as a share, not seconds: \(part.value)")
    }
    check(plain.findings.allSatisfy { $0.severity == .good } || !plain.findings.contains { $0.title.contains("pause") },
          "the pause is never a finding of its own")

    // Over the top: hands thrown outward on the way down.
    let outside = analyse { $0.handsOutside = 0.6 }
    print("hand path: \(fmt(plain.handPathShiftPct ?? -99, 0))% on a clean swing, \(fmt(outside.handPathShiftPct ?? -99, 0))% with the hands thrown 60% outward")
    check(abs((plain.handPathShiftPct ?? 99) - 8) < 8, "clean swing hand path should be near the professionals' middle")
    check(abs((outside.handPathShiftPct ?? 0) - 60) < 10, "hands thrown outward should read about 60%, got \(outside.handPathShiftPct ?? -99)")
    check(outside.findings.contains { $0.title.contains("over the top") && $0.severity == .watch && $0.drill != nil }, "over-the-top finding missing")
    check(!outside.findings.contains { $0.title.contains("over the top") && $0.severity == .fault }, "over the top is never a fault from one swing")
    check(plain.findings.contains { $0.title == "Hands come down on path" }, "a clean swing's hand path should read as fine")
    check(FocusArea.overTheTop.row(outside)?.severity == .watch && FocusArea.overTheTop.row(plain)?.severity == .good, "hand path scorecard line")
    check(FocusArea.overTheTop.row(value: 39)?.severity == .good && FocusArea.overTheTop.row(value: 41)?.severity == .watch, "hand path limit is 40%")
    let faceOn = analyse { $0.faceOn = true }
    check(faceOn.handPathShiftPct == nil && FocusArea.overTheTop.row(faceOn) == nil, "hand path is only judged down the line")
    check(FocusArea.weightShift.row(faceOn) != nil && FocusArea.weightShift.row(plain) == nil, "weight shift is only judged face-on")
    // About the hips, never "weight" (a camera cannot see it), and never a fault.
    check(FocusArea.weightShift.row(value: -3)?.headline == "Hips behind their start" && FocusArea.weightShift.row(value: -40)?.severity == .watch, "hips behind their start: watch at most")
    for text in [FocusArea.weightShift.title, FocusArea.weightShift.shortName, FocusArea.weightShift.row(value: -3)?.headline ?? "", FocusArea.weightShift.row(value: -3)?.name ?? "",
                 FocusArea.weightShift.row(value: 15)?.headline ?? "", FocusArea.weightShift.tendency(sessionMiddle: 5) ?? "", Coaching.cue(.weightShift, plain) ?? ""] {
        check(!text.isEmpty && !text.lowercased().contains("weight"), "the hips-to-target wording must not claim to see weight: \(text)")
    }

    // My miss: the scorecard leads with the usual cause that showed up.
    func made(_ set: (inout SwingMetrics) -> Void) -> SwingMetrics {
        var m = SwingMetrics()
        m.addressTime = 0; m.topTime = 0.75; m.impactTime = 1; m.tempoRatio = 3
        m.hipDriftPct = 2; m.postureChange = -2; m.headMoveImpactPct = 18; m.headRisePct = -14; m.handPathShiftPct = 10
        set(&m)
        return m
    }
    let clean = made { _ in }
    let slicer = made { $0.handPathShiftPct = 55 }
    check(Miss.slice.lead(slicer).area == .overTheTop && Miss.slice.lead(slicer).found, "a slicer who comes over the top leads with the hand path")
    check(Miss.slice.lead(slicer).note.hasPrefix("For your slice:"), "the note ties the verdict to the slice")
    check(Miss.slice.lead(clean).area == .overTheTop && !Miss.slice.lead(clean).found, "nothing off: still show the first cause's number")
    check(Miss.slice.lead(clean).note.contains("clubface"), "nothing off: point at what the camera can't see")
    // Early extension is a hook and thin-shot cause, not a slice cause.
    let extender = made { $0.hipDriftPct = 25 }
    check(Miss.hook.lead(extender).area == .earlyExtension && Miss.slice.lead(extender).area == .overTheTop, "each miss looks at its own causes")
    // A clear fault outranks an earlier cause that is only a little off.
    let both = made { $0.hipDriftPct = 14; $0.postureChange = -20 }
    check(Miss.hook.lead(both).area == .posture, "a clear fault comes before a slight one")
    // The head counts for a thin shot when it lifts and for a fat shot when it drops.
    let lifter = made { $0.headRisePct = 15 }
    let dipper = made { $0.headRisePct = -40 }
    check(Miss.thin.lead(lifter).area == .head && Miss.thin.lead(lifter).found, "a lifting head explains a thin shot")
    check(!Miss.thin.lead(dipper).found, "a dropping head does not explain a thin shot")
    var faceOnDip = SwingMetrics()
    faceOnDip.tempoRatio = 3; faceOnDip.swayPct = 5; faceOnDip.hipShiftImpactPct = -4; faceOnDip.headMoveImpactPct = 20
    check(Miss.fat.lead(faceOnDip).area == .weightShift && Miss.fat.lead(faceOnDip).found, "hanging back explains a fat shot")
    check(Miss.slice.lead(faceOnDip).area == nil && Miss.slice.lead(faceOnDip).note.contains("down the line"), "a slice can't be read face-on, and the note says so")

    // One stored choice covers areas and misses, and old choices still read.
    check(PracticeChoice(raw: "posture") == .area(.posture) && PracticeChoice(raw: "auto") == .area(.auto), "older stored choices still work")
    check(PracticeChoice(raw: "miss-slice") == .miss(.slice) && PracticeChoice.miss(.fat).raw == "miss-fat", "a miss is stored by name")
    check(PracticeChoice(raw: "nonsense") == .area(.auto), "an unknown choice falls back to Automatic")
    check(PracticeChoice.miss(.slice).lead(for: slicer, recent: []).area == .overTheTop, "working on a slice leads with the hand path")
    check(PracticeChoice.miss(.slice).lead(for: faceOnDip, recent: [faceOnDip]).area == .weightShift, "no reading for the miss: fall back to what was off")
    check(PracticeChoice.area(.auto).lead(for: extender, recent: [extender]).area == .earlyExtension && PracticeChoice.area(.auto).lead(for: extender, recent: [extender]).note == nil, "Automatic is unchanged")
    for miss in Miss.allCases {
        check(!miss.causes.isEmpty && miss.causes.allSatisfy { FocusArea.measured.contains($0.area) }, "\(miss.name): every cause is something the app measures")
    }
    print("my-miss checks done")
}

print("\n== A left-hander's walk-through: each common fault, right-handed and left-handed ==")
do {
    // The owner is left-handed. Each fault people are likely to bring is made right-handed and
    // as its mirror image with the Left-handed switch on, and again with the switch forgotten.
    // The left-hander must be measured the same and told the same.
    struct Issue {
        var name: String
        var area: FocusArea
        var miss: Miss?
        var configure: (inout SyntheticSwing) -> Void
    }
    let issues: [Issue] = [
        Issue(name: "Hips move toward the ball (early extension)", area: .earlyExtension, miss: .hook) { $0.earlyExtension = 0.3 },
        Issue(name: "Standing up out of posture", area: .posture, miss: .thin) { $0.standUp = 0.5 },
        Issue(name: "Over the top", area: .overTheTop, miss: .slice) { $0.handsOutside = 0.6 },
        Issue(name: "Tempo quicker than tour players", area: .tempo, miss: nil) { $0.back = 0.6; $0.down = 0.3 },
        Issue(name: "Tempo slower than tour players", area: .tempo, miss: nil) { $0.back = 1.8; $0.down = 0.3 },
        Issue(name: "Sway off the ball (face-on)", area: .sway, miss: .fat) { $0.faceOn = true; $0.sway = 0.35 },
    ]
    for issue in issues {
        var right = SyntheticSwing()
        issue.configure(&right)
        var left = right
        left.mirrored = true
        let r = SwingAnalyzer(track: right.make().track, leftHanded: false, faceOn: right.faceOn).analyze()
        let l = SwingAnalyzer(track: left.make().track, leftHanded: true, faceOn: left.faceOn).analyze()
        let forgot = SwingAnalyzer(track: left.make().track, leftHanded: false, faceOn: left.faceOn).analyze()
        guard let rr = issue.area.row(r), let lr = issue.area.row(l), let fr = issue.area.row(forgot),
              let rv = issue.area.reading(r), let lv = issue.area.reading(l) else {
            check(false, "\(issue.name): no reading right- or left-handed")
            continue
        }
        print("\(issue.name)")
        print("  right-handed: \(rr.headline), \(rr.value)   left-handed: \(lr.headline), \(lr.value)")
        check(r.detectedLeftHanded == false && l.detectedLeftHanded == true && forgot.detectedLeftHanded == true,
              "\(issue.name): the mirror image must read as left-handed, switch on or off")
        // Tempo is described, never marked down; everything else here should be remarked on.
        check(issue.area == .tempo ? rr.headline.contains("tour tempo") && rr.severity == .good : rr.severity != .good,
              "\(issue.name): the right-hander should be told (\(rr.headline))")
        check(lr.headline == rr.headline && lr.severity == rr.severity && fr.headline == rr.headline,
              "\(issue.name): the left-hander is told \(lr.headline), the right-hander \(rr.headline)")
        check(abs(lv - rv) <= max(1.5, 0.05 * abs(rv)), "\(issue.name): left-hander reads \(lv), right-hander \(rv)")
        let cue = Coaching.cue(issue.area, l) ?? "none"
        print("  in your ear: \(Coaching.line(for: l, focus: issue.area))")
        print("  drill: \(issue.area.drill ?? "none")")
        check(Coaching.cue(issue.area, l) == Coaching.cue(issue.area, r) && !cue.lowercased().contains("left") && !cue.lowercased().contains("right"),
              "\(issue.name): the pointer must be the same either way and not name a side (\(cue))")
        for text in [lr.headline, lr.note, issue.area.drill ?? "", cue] {
            let words = text.lowercased().split { !$0.isLetter }.map(String.init)
            check(!words.contains("left") && !(words.contains("right") && !text.contains("right after")),
                  "\(issue.name): wording names a side, which is backwards for a left-hander: \(text)")
        }
        if let miss = issue.miss {
            let lead = miss.lead(l)
            print("  working on a \(miss.name): \(lead.note)")
            check(lead.found && lead.area == miss.lead(r).area, "\(issue.name): working on a \(miss.name) should find the same cause for a left-hander")
        }
        // A whole left-handed session of it reads the same as the right-handed one.
        let ls = SessionSummary.make(swings: Array(repeating: l, count: 6)), rs = SessionSummary.make(swings: Array(repeating: r, count: 6))
        check(ls.headline == rs.headline && ls.drill == rs.drill, "\(issue.name): session summary differs for a left-hander (\(ls.headline) / \(rs.headline))")
    }
    // A clean left-handed swing is left alone.
    var clean = SyntheticSwing(); clean.mirrored = true
    let m = SwingAnalyzer(track: clean.make().track, leftHanded: true).analyze()
    check(m.detectedLeftHanded == true && FocusArea.measured.allSatisfy { $0.row(m).map { $0.severity == .good } ?? true }
          && !m.findings.contains { $0.title.contains("handed") }, "a clean left-handed swing should get no remarks and no note about handedness")
    // Face-on, hands hidden at the top: the top of the backswing is back above where the hands
    // started, so only the reach on the way there shows which way the golfer faces.
    var hidden = SyntheticSwing(); hidden.faceOn = true; hidden.mirrored = true
    var (track, _) = hidden.make()
    let found = SwingAnalyzer(track: track, leftHanded: true, faceOn: true).analyze()
    if let topTime = found.topTime, let addressTime = found.addressTime, let top = track.index(nearest: topTime), let start = track.index(nearest: addressTime),
       let lw = track.frames[start].joints["leftWrist"], let rw = track.frames[start].joints["rightWrist"] {
        for i in max(start + 1, top - 6)..<track.frames.count where i <= top + 6 {
            track.frames[i].joints["leftWrist"] = JointPoint(x: lw.x, y: lw.y - 0.3, c: 0.9)
            track.frames[i].joints["rightWrist"] = JointPoint(x: rw.x, y: rw.y - 0.3, c: 0.9)
        }
        let unset = SwingAnalyzer(track: track, leftHanded: false, faceOn: true).analyze()
        print("face-on left-hander, hands above the start at the top, switch off: \(unset.detectedLeftHanded == true ? "read as left-handed" : "read as right-handed")")
        check(unset.tempoRatio == nil || unset.detectedLeftHanded == true, "hands hidden at the top: the reach going back should still show a left-hander")
    } else {
        check(false, "face-on left-handed swing not found")
    }
}

print("== The swing drawn as one line (SwingTrace) ==")
// Small steps with the types written out: long mixed expressions take the compiler minutes.
struct TracedSwing {
    var track: PoseTrack
    var metrics: SwingMetrics
    var trace: SwingTrace?
}
func tracedSwing(_ configure: (inout SyntheticSwing) -> Void) -> TracedSwing {
    var g = SyntheticSwing()
    configure(&g)
    let track: PoseTrack = g.make().track
    let m: SwingMetrics = SwingAnalyzer(track: track, leftHanded: g.mirrored, faceOn: g.faceOn).analyze()
    return TracedSwing(track: track, metrics: m, trace: SwingTrace.make(track: track, metrics: m, faceOn: g.faceOn))
}
func handsOf(_ f: PoseFrame) -> SwingTrace.Point? {
    guard let l = f.point(.leftWrist), let r = f.point(.rightWrist) else { return nil }
    return SwingTrace.Point(t: f.t, x: Double(l.x + r.x) / 2, y: Double(l.y + r.y) / 2)
}
func hipMiddleX(_ f: PoseFrame) -> Double? {
    guard let l = f.point(.leftHip), let r = f.point(.rightHip) else { return nil }
    return Double(l.x + r.x) / 2
}
func lineLength(_ points: [SwingTrace.Point]) -> Double {
    var total = 0.0
    for i in points.indices.dropFirst() {
        let dx: Double = points[i].x - points[i - 1].x
        let dy: Double = points[i].y - points[i - 1].y
        total += (dx * dx + dy * dy).squareRoot()
    }
    return total
}
func near(_ a: Double?, _ b: Double?, _ within: Double) -> Bool {
    guard let a, let b else { return false }
    return abs(a - b) < within
}
do {
    let plain = tracedSwing { _ in }
    let address: Double = plain.metrics.addressTime ?? 0
    let top: Double = plain.metrics.topTime ?? 0
    let impact: Double = plain.metrics.impactTime ?? 0
    let addressFrame: PoseFrame? = plain.track.frame(nearest: address)
    if let trace = plain.trace, let frame = addressFrame, let start = handsOf(frame), let hipX = hipMiddleX(frame) {
        print("down the line: \(trace.back.count) points back, \(trace.down.count) down, \(trace.through.count) through, drawn from the \(trace.source.name.lowercased())")
        check(trace.source == .hands, "with no club tracked the line is the hands")
        check(trace.back.count > 10 && trace.down.count > 5 && trace.through.count > 5, "all three parts of the swing are drawn")
        check(near(trace.back.first?.x, start.x, 0.01) && near(trace.back.first?.y, start.y, 0.01), "the line starts at the hands at address")
        check(trace.back.last == trace.down.first && trace.down.last == trace.through.first, "the three parts join without a gap")
        var times: [Double] = trace.back.map { $0.t }
        times += trace.down.dropFirst().map { $0.t }
        times += trace.through.dropFirst().map { $0.t }
        var forward = true
        for i in times.indices.dropFirst() where times[i] <= times[i - 1] { forward = false }
        check(forward, "the line runs forward in time")
        check(near(trace.back.last?.t, top, 0.02) && near(trace.down.last?.t, impact, 0.02), "back ends at the top and down ends at impact")
        // The hands go up going back: the top of the line is well above its start.
        let topY: Double = trace.back.last?.y ?? 1
        check(topY < start.y - 0.1, "the backswing part climbs")
        // Playing: nothing before address, part of the backswing halfway up, everything at the end.
        let half: Double = address + (top - address) / 2
        check(trace.points(.back, upTo: address).isEmpty && trace.points(.down, upTo: half).isEmpty, "nothing is drawn before it has happened")
        let partial: [SwingTrace.Point] = trace.points(.back, upTo: half)
        check(partial.count > 2 && partial.count < trace.back.count && near(partial.last?.t, half, 1e-9), "a playing clip draws the line up to now, ending exactly there")
        let after: Double = (trace.end ?? 0) + 1
        check(trace.points(.through, upTo: after) == trace.through, "once the swing is over the whole line is drawn")

        // The marks at address.
        if let nose = frame.point(.nose), let box = trace.headBox, let line = trace.hipLine, let spine = trace.spineLine, let hip = frame.point(.leftHip) {
            check(box.contains(x: Double(nose.x), y: Double(nose.y)), "the head box is round the head")
            check(near(box.width * plain.track.aspect, box.height, 1e-9), "the head box is square on the screen")
            let behind: Double = (line.x1 - hipX) * (start.x - hipX)
            check(line.x1 == line.x2 && behind < 0, "down the line the hip line stands behind the backside, away from the ball")
            check(abs(line.x1 - hipX) < 0.12, "the hip line is close behind the hips, not across the picture")
            check(line.y1 < Double(hip.y) && line.y2 > Double(hip.y), "the hip line runs past the hips above and below")
            check(near(spine.x1, hipX, 1e-9) && spine.y2 < spine.y1, "the spine line runs up from the hips")
        } else {
            check(false, "the marks at address should all be there down the line")
        }
    } else {
        check(false, "a plain swing should give a trace")
    }

    // A left-hander is the mirror image: the line and the marks mirror with them.
    let lefty = tracedSwing { $0.mirrored = true }
    if let a = plain.trace, let b = lefty.trace, a.back.count == b.back.count, let la = a.hipLine, let lb = b.hipLine, let ba = a.headBox, let bb = b.headBox {
        let mine: [SwingTrace.Point] = a.back + a.down + a.through
        let theirs: [SwingTrace.Point] = b.back + b.down + b.through
        var worst = 0.0
        for i in 0..<min(mine.count, theirs.count) {
            worst = max(worst, abs(mine[i].x - (1 - theirs[i].x)))
            worst = max(worst, abs(mine[i].y - theirs[i].y))
        }
        print("left-hander: line differs from the mirror image by at most \(fmt(worst * 100, 2))% of the picture")
        check(mine.count == theirs.count && worst < 0.01, "a left-hander's line is the mirror image of a right-hander's")
        check(near(la.x1, 1 - lb.x1, 0.01) && near(ba.x, 1 - bb.x - bb.width, 0.01), "a left-hander's marks are the mirror image too")
    } else {
        check(false, "a left-handed swing should give the same trace, mirrored")
    }

    // Tracker jitter is smoothed out of the line, and the ends stay put.
    let jittery = tracedSwing { $0.noise = 0.008 }
    let clean = tracedSwing { $0.noise = 0 }
    if let j = jittery.trace, let c = clean.trace, let from = jittery.metrics.addressTime, let to = jittery.metrics.topTime {
        let raw: [SwingTrace.Point] = jittery.track.frames.filter { $0.t >= from && $0.t <= to }.compactMap(handsOf)
        let smooth: Double = lineLength(j.back), tracked: Double = lineLength(raw), ideal: Double = lineLength(c.back)
        print("jitter: backswing line \(fmt(smooth, 3)) long smoothed, \(fmt(tracked, 3)) as tracked, \(fmt(ideal, 3)) with no jitter")
        check(smooth < tracked && smooth < 1.25 * ideal, "smoothing takes most of the jitter out of the line")
    } else {
        check(false, "a jittery swing should still give a trace")
    }
    let three: [SwingTrace.Point] = [SwingTrace.Point(t: 0, x: 0, y: 0), SwingTrace.Point(t: 0.02, x: 1, y: 1), SwingTrace.Point(t: 0.04, x: 0, y: 0)]
    let eased: [SwingTrace.Point] = SwingTrace.smoothed(three)
    check(eased[0] == three[0] && eased[2] == three[2] && eased[1].x < 1 && eased[1].x > 0, "smoothing eases a spike and leaves the ends alone")

    // Face-on: the line stands outside the trail hip, the side the hands swing back to.
    let front = tracedSwing { $0.faceOn = true }
    let frontAddress: Double = front.metrics.addressTime ?? 0
    let frontTop: Double = front.metrics.topTime ?? 0
    if let trace = front.trace, let frame = front.track.frame(nearest: frontAddress), let lh = frame.point(.leftHip), let rh = frame.point(.rightHip),
       let start = handsOf(frame), let line = trace.hipLine {
        var swung = 0.0
        for f in front.track.frames where f.t >= frontAddress && f.t <= frontTop {
            guard let h = handsOf(f) else { continue }
            if abs(h.x - start.x) > abs(swung) { swung = h.x - start.x }
        }
        let outer: Double = swung < 0 ? Double(min(lh.x, rh.x)) : Double(max(lh.x, rh.x))
        let outside: Double = (line.x1 - outer) * swung
        check(outside > 0 && abs(line.x1 - outer) < 0.1, "face-on the hip line stands just outside the trail hip")
        check(trace.headBox != nil, "face-on has a head box too")
    } else {
        check(false, "a face-on swing should give a trace with a hip line")
    }

    // The club head is drawn only when the club was followed well on this swing.
    func clubTrack(headSeen: Bool? = true, seen: (Int) -> Bool) -> ClubTrack {
        var frames: [ClubFrame] = []
        for (i, f) in plain.track.frames.enumerated() {
            guard let h = handsOf(f) else { continue }
            frames.append(ClubFrame(t: f.t, hx: h.x, hy: h.y, angle: 90, length: 0.2, conf: seen(i) ? 0.8 : 0.05))
        }
        return ClubTrack(aspect: plain.track.aspect, frames: frames, headSeen: headSeen)
    }
    let holeFrom: Double = address + (impact - address) * 0.4
    let holeTo: Double = address + (impact - address) * 0.75
    let first: Int = plain.track.frames.firstIndex { $0.t >= holeFrom } ?? 0
    let last: Int = plain.track.frames.firstIndex { $0.t >= holeTo } ?? 0
    let good = SwingTrace.make(track: plain.track, metrics: plain.metrics, faceOn: false, club: clubTrack { $0 % 10 != 0 })
    let patchy = SwingTrace.make(track: plain.track, metrics: plain.metrics, faceOn: false, club: clubTrack { $0 % 2 == 0 })
    let holed = SwingTrace.make(track: plain.track, metrics: plain.metrics, faceOn: false, club: clubTrack { $0 < first || $0 > last })
    check(good?.source == .clubHead, "a club followed in nine pictures of ten is drawn at its head")
    // The made-up shaft hangs 0.2 of the picture straight down from the hands.
    let headY: Double = good?.back.first?.y ?? 0
    let handY: Double = plain.trace?.back.first?.y ?? 0
    check(abs(headY - handY - 0.2) < 0.02, "the club-head line is where the club head is")
    check(patchy?.source == .hands, "a club found in only half the pictures falls back to the hands")
    // The motion method knows which way the shaft points, not where the head is (seen on the
    // first real phone clips), so however steadily it followed the club the hands are drawn.
    let guessed = SwingTrace.make(track: plain.track, metrics: plain.metrics, faceOn: false, club: clubTrack(headSeen: nil) { $0 % 10 != 0 })
    check(guessed?.source == .hands, "a club whose head was only guessed at is never drawn as the club head")
    check(guessed?.plane?.ball.source == .estimated, "and its guessed tip is not taken for the ball")
    let old: ClubTrack? = try? JSONDecoder().decode(ClubTrack.self, from: Data("{\"aspect\":0.5,\"frames\":[]}".utf8))
    check(old != nil && old?.headSeen == nil, "a club saved before this is read, as one whose head was not seen")
    check(holed?.source == .hands, "a club lost for a third of the swing falls back to the hands")
    check(good?.hipLine == plain.trace?.hipLine && good?.headBox == plain.trace?.headBox, "the marks are the same whichever line is drawn")

    // The plane line: from the ball up through the elbows at address, down the line only.
    if let trace = plain.trace, let frame = addressFrame, let start = handsOf(frame), let hipX = hipMiddleX(frame),
       let plane = trace.plane, let le = frame.point(.leftElbow), let re = frame.point(.rightElbow),
       let la = frame.point(.leftAnkle), let ra = frame.point(.rightAnkle), let nose = frame.point(.nose) {
        let ball = plane.ball
        let line = plane.line
        print("plane line: ball estimated \(fmt(abs(ball.x - start.x) * plain.track.aspect, 2)) of the picture's height out from the hands, \(fmt(ball.y - start.y, 2)) below them")
        check(ball.source == .estimated && !ball.isExact, "with nothing marked the ball's spot is an estimate, and says so")
        let sameSide: Double = (ball.x - hipX) * (start.x - hipX)
        check(sameSide > 0 && abs(ball.x - hipX) > abs(start.x - hipX), "the ball is out beyond the hands, on their side of the hips")
        check(ball.y > Double(max(la.y, ra.y)), "the ball is on the ground, below the ankles")
        check(line.x1 == ball.x && line.y1 == ball.y, "the plane line starts at the ball")
        // Through the middle of the elbows: the same slope from the ball to them as to the far end.
        let elbowX: Double = Double(le.x + re.x) / 2, elbowY: Double = Double(le.y + re.y) / 2
        let cross: Double = (elbowX - ball.x) * (line.y2 - ball.y) - (elbowY - ball.y) * (line.x2 - ball.x)
        check(abs(cross) < 1e-9, "the plane line runs through the elbows")
        check(line.y2 < Double(nose.y), "the plane line carries on up past the head")
    } else {
        check(false, "a swing filmed down the line should get a plane line")
    }
    check(front.trace != nil && front.trace?.plane == nil, "face-on there is no plane line")
    if let a = plain.trace?.plane, let b = lefty.trace?.plane {
        check(near(a.ball.x, 1 - b.ball.x, 0.01) && near(a.line.x2, 1 - b.line.x2, 0.02) && near(a.line.y2, b.line.y2, 0.02), "a left-hander's plane line is the mirror image")
    } else {
        check(false, "a left-handed swing should get a plane line too")
    }
    func planeFor(_ clubName: String?, ball: SwingTrace.Ball? = nil) -> SwingTrace.Plane? {
        SwingTrace.make(track: plain.track, metrics: plain.metrics, faceOn: false, clubName: clubName, ball: ball)?.plane
    }
    let handX: Double = addressFrame.flatMap(handsOf)?.x ?? 0
    let driverReach: Double = abs((planeFor("Driver")?.ball.x ?? handX) - handX)
    let ironReach: Double = abs((planeFor("7 Iron")?.ball.x ?? handX) - handX)
    let wedgeReach: Double = abs((planeFor("SW")?.ball.x ?? handX) - handX)
    check(driverReach > ironReach && ironReach > wedgeReach && wedgeReach > 0, "a longer club puts the ball farther out")
    check(SwingTrace.shaftAngle(club: "5 Iron") < SwingTrace.shaftAngle(club: "9 Iron") && SwingTrace.shaftAngle(club: "PW") == SwingTrace.shaftAngle(club: "wedge")
          && SwingTrace.shaftAngle(club: "3 Wood") == SwingTrace.shaftAngle(club: "fairway") && SwingTrace.shaftAngle(club: nil) == 58, "each kind of club has its lean")
    // A spot the golfer marked is used as it is: the club-head end of the shaft line they drew, else the ball they tapped.
    let shaft = Drawing(kind: .plane, points: [CGPoint(x: 0.5, y: 0.6), CGPoint(x: 0.62, y: 0.9)])
    let tap = Drawing(kind: .ball, points: [CGPoint(x: 0.7, y: 0.88)])
    let drawnBall = SwingTrace.markedBall(in: [tap, shaft])
    check(drawnBall == SwingTrace.Ball(x: 0.62, y: 0.9, source: .drawn), "the lower end of a drawn shaft line is the ball")
    check(SwingTrace.markedBall(in: [tap]) == SwingTrace.Ball(x: 0.7, y: 0.88, source: .tapped) && SwingTrace.markedBall(in: []) == nil, "a tapped ball is used when no shaft line is drawn")
    let exact = planeFor("7 Iron", ball: drawnBall)
    check(exact?.ball == drawnBall && exact?.ball.isExact == true && exact?.line.x1 == 0.62, "a marked ball is where the plane line starts")
    // A club tracked confidently at address points at the ball with its head.
    let clubAtBall = SwingTrace.make(track: plain.track, metrics: plain.metrics, faceOn: false, club: clubTrack { _ in true })
    check(clubAtBall?.plane?.ball.source == .club, "a club tracked at address gives the ball's spot")
    check(SwingTrace.make(track: plain.track, metrics: plain.metrics, faceOn: false, club: clubTrack { _ in true }, ball: drawnBall)?.plane?.ball == drawnBall, "what the golfer marked beats the tracked club")

    // No swing found, no line.
    check(SwingTrace.make(track: plain.track, metrics: SwingMetrics(), faceOn: false) == nil, "no swing found gives no trace")
    check(SwingTrace.Source.hands.name == "Hands" && SwingTrace.Source.clubHead.name == "Club head", "the line says what it follows")
}

// MARK: Posture seen from behind the ball: side bend must never read as standing up

/// The line from hips to shoulders as a camera behind the ball sees it, for an upper body bent
/// forward, turned open toward the target and bent toward the trail side (all in degrees).
func seenFromBehind(forward: Double, open: Double, trailBend: Double, leftHanded: Bool = false) -> Double {
    let rad: Double = .pi / 180
    let towardBall: Double = tan(forward * rad) * cos(open * rad) + tan(trailBend * rad) * sin(open * rad)
    let side: Double = leftHanded ? -1 : 1
    let hips = CGPoint(x: 0.5, y: 0.6)
    let shoulders = CGPoint(x: 0.5 + side * 0.2 * towardBall, y: 0.4)
    return SwingAnalyzer.spineAngle(shoulders: shoulders, hips: hips, leftHanded: leftHanded)
}

do {
    print("\nPosture seen from behind the ball")
    check(near(seenFromBehind(forward: 30, open: 0, trailBend: 0), 30, 0.01), "square to the camera, forward bend reads as it is")
    var worst: Double = 0
    for forward in [20.0, 30.0, 40.0] {
        for open in [0.0, 10.0, 20.0, 30.0, 40.0, 50.0] {
            let plain: Double = seenFromBehind(forward: forward, open: open, trailBend: 0)
            for bend in [10.0, 20.0, 30.0, 40.0] {
                let bent: Double = seenFromBehind(forward: forward, open: open, trailBend: bend)
                worst = min(worst, bent - plain)
            }
        }
    }
    check(worst >= 0, "bending toward the trail side never makes the upper body look more upright (worst \(fmt(worst)) degrees)")
    // What it can do is the opposite: stand in for forward bend that has gone.
    let held: Double = seenFromBehind(forward: 20, open: 35, trailBend: 25)
    print("  10 degrees of forward bend lost, 25 of side bend added, chest 35 open: reads \(fmt(held, 1)) against 30 at address")
    check(held > 30 - 11, "side bend and turn can hide lost forward bend; they cannot fake it")
    // Turn alone tips the line a little more upright, but not past the limit until it is extreme.
    let turned: Double = seenFromBehind(forward: 30, open: 45, trailBend: 0) - 30
    print("  chest 45 degrees open and no side bend: reads \(fmt(turned, 1)) degrees")
    check(turned < 0 && Reference.postureChange.severity(turned) == .good, "turn alone, even 45 degrees of it, gets no remark")
    let lefty: Double = seenFromBehind(forward: 30, open: 30, trailBend: 20, leftHanded: true)
    check(near(lefty, seenFromBehind(forward: 30, open: 30, trailBend: 20), 0.0001), "a left-hander reads the same")

    // Said after "Also, …" with nothing else round it, a headline has to name what it is about.
    let cameUp: String = FocusArea.posture.row(value: -12)?.headline ?? ""
    let stoodUp: String = FocusArea.posture.row(value: -20)?.headline ?? ""
    let headUp: String = FocusArea.head.row(value: 0)?.headline ?? ""
    check(cameUp.hasPrefix("Chest") && stoodUp.hasPrefix("Chest"), "the posture lines say what came up (\(cameUp) / \(stoodUp))")
    var lifting = SwingMetrics()
    lifting.headMoveImpactPct = 12; lifting.headRisePct = 9
    let headLine: String = FocusArea.head.row(lifting)?.headline ?? headUp
    check(!headLine.lowercased().contains(cameUp.lowercased()) && !cameUp.lowercased().contains(headLine.lowercased()), "the posture line cannot be mistaken for the head line")
    var both = SwingMetrics()
    both.tempoRatio = 3.2; both.hipDriftPct = 25; both.postureChange = -12
    let said: String = both.spokenSummary(focus: .earlyExtension)
    print("  spoken: \(said)")
    check(said.hasSuffix("Also, chest came up a little."), "the every-swing voice names what came up")
    check((FocusArea.posture.tendency(sessionMiddle: -10) ?? "").hasPrefix("Chest tends"), "so does the session's tendency")
    for text in [cameUp, stoodUp, FocusArea.posture.row(value: -12)?.note ?? "", FocusArea.posture.tendency(sessionMiddle: -10) ?? ""] {
        check(!text.lowercased().contains("spine") && !text.lowercased().contains("forward bend"), "posture wording describes what the camera sees, not the spine: \(text)")
    }
}

print("\n== The 3D figure between pictures, and marks on the timeline ==")
do {
    // Which 3D numbers the screen shows: only those that passed on the professional swings.
    let downTheLine: [BodyNumber] = Kinematics.shown(faceOn: false)
    check(downTheLine == [.forwardBend, .pelvisTurnAtTop], "down the line the 3D view shows forward bend and pelvis turn at the top only")
    check(Kinematics.shown(faceOn: true).isEmpty, "face-on the 3D view shows no number")
    check(!downTheLine.contains(.chestTurn) && !downTheLine.contains(.pelvisTurnAtImpact) && !downTheLine.contains(.sequence),
          "chest turn, turn at impact and the sequence are not shown from the 3D model")

    // The figure and its numbers at any moment, so they can move with the video.
    let track: Pose3DTrack = make3D(pelvisPeak: 0.4, chestPeak: 0.6, handsPeak: 0.85)
    let sign: Double = Kinematics.turnSign(track, topIndex: track.index(nearest: 0.9))
    let k: Int = 40
    let before: Pose3DFrame = track.frames[k], after: Pose3DFrame = track.frames[k + 1]
    let halfway: Double = (before.t + after.t) / 2
    if let between = track.frame(at: halfway), let p = before.joints["leftShoulder"], let q = after.joints["leftShoulder"],
       let r = between.joints["leftShoulder"] {
        let wanted: Float = (p[0] + q[0]) / 2
        check(abs(r[0] - wanted) < 1e-5 && between.joints.count == before.joints.count, "halfway between two pictures every joint is halfway")
    } else { check(false, "the figure should exist between two pictures") }
    let exact: Pose3DFrame? = track.frame(at: before.t)
    check(exact?.joints["leftHip"] == before.joints["leftHip"], "on a picture the figure is that picture")
    check(track.frame(at: -5)?.t == track.frames.first?.t && track.frame(at: 99)?.t == track.frames.last?.t, "before the first picture and after the last it holds still")
    check(Pose3DTrack(frames: []).frame(at: 1) == nil, "no pictures, no figure")
    let a: Double = Kinematics.angles(track, at: k, sign: sign).chestTurn ?? 0
    let b: Double = Kinematics.angles(track, at: k + 1, sign: sign).chestTurn ?? 0
    let mid: Double = Kinematics.angles(track, time: halfway, sign: sign).chestTurn ?? -999
    check(abs(mid - (a + b) / 2) < 1e-6, "the live chest turn slides evenly between two pictures")
    let atTop: Double = Kinematics.angles(track, time: 0.9, sign: sign).chestTurn ?? 0
    check(abs(atTop - 90) < 3, "and reads 90 at the top, as the table does")
    var withHips: Pose3DTrack = track
    withHips.frames[k].hips = [0, 0, -3]
    withHips.frames[k + 1].hips = [0.1, 0, -3]
    let slid: Float = withHips.frame(at: halfway)?.hips?[0] ?? -1
    check(abs(slid - 0.05) < 1e-5, "where the hips are slides between pictures too")

    // The made-up 3D swing behind the simulator's screenshot: a whole figure with a textbook turn.
    let demo: Pose3DTrack = Synthetic3D.track(address: 1.0, top: 1.9, impact: 2.2)
    let demoTop: Int? = demo.index(nearest: 1.9)
    let demoSign: Double = Kinematics.turnSign(demo, topIndex: demoTop)
    let demoAtTop: BodyAngles = Kinematics.angles(demo, at: demoTop ?? 0, sign: demoSign)
    let demoAtAddress: BodyAngles = Kinematics.angles(demo, at: 0, sign: demoSign)
    let demoAtImpact: BodyAngles = Kinematics.angles(demo, time: 2.2, sign: demoSign)
    print("  made-up 3D swing: top pelvis \(fmt(demoAtTop.pelvisTurn ?? -1, 0))°, chest \(fmt(demoAtTop.chestTurn ?? -1, 0))°; impact pelvis \(fmt(demoAtImpact.pelvisTurn ?? -1, 0))°, chest \(fmt(demoAtImpact.chestTurn ?? -1, 0))°; bend \(fmt(demoAtAddress.chestBend ?? -1, 0))°")
    check(abs((demoAtTop.pelvisTurn ?? 0) - 45) < 3 && abs((demoAtTop.chestTurn ?? 0) - 90) < 4, "the made-up 3D swing turns 45 and 90 at the top")
    check(abs((demoAtAddress.chestBend ?? 0) - 35) < 2, "and bends forward 35 at address")
    check((demoAtImpact.pelvisTurn ?? 0) < -30 && (demoAtImpact.chestTurn ?? 0) < -15, "and is open to the target at impact, pelvis more than chest")
    var whole: Bool = true
    for frame in demo.frames {
        for (from, to) in Pose3DTrack.bones where frame.joints[from]?.count != 3 || frame.joints[to]?.count != 3 { whole = false }
    }
    check(whole && demo.frames.count > 60, "every line of the figure has both its joints in every picture")
    check(Kinematics.sequence(demo, topTime: 1.9, impactTime: 2.2)?.isProximalToDistal == true, "its pelvis peaks before its chest, and its chest before its hands")
    let headUp: Bool = demo.frames.allSatisfy { ($0.joints["centerHead"]?[1] ?? 0) > 0.5 && ($0.joints["leftAnkle"]?[1] ?? 0) < -0.8 }
    check(headUp, "head above the hips and feet on the ground throughout")
    check(Pose3DTrack.sampleTimes(address: 1, top: 1.9, impact: 2.2).count == 79, "the moments the model is run at are unchanged")

    // Marks: where to look in the video for each scorecard line that is off.
    let clean: TracedSwing = tracedSwing { _ in }
    check(clean.metrics.timelineMarks().isEmpty, "a swing with nothing off has no marks on its timeline")
    let stoodUp: TracedSwing = tracedSwing { $0.earlyExtension = 0.3; $0.standUp = 0.3 }
    let marks: [TimelineMark] = stoodUp.metrics.timelineMarks()
    print("  marks: " + marks.map { "\($0.name) at \(fmt($0.time))" }.joined(separator: ", "))
    check(marks.contains { $0.name == "Hips toward ball" } && marks.contains { $0.name == "Posture" }, "hips toward the ball and posture are both marked")
    let impact: Double = stoodUp.metrics.impactTime ?? -1
    check(marks.allSatisfy { $0.severity != .good }, "only lines that are off are marked")
    check(marks.filter { $0.name == "Posture" || $0.name == "Hips toward ball" }.allSatisfy { abs($0.time - impact) < 1e-9 }, "both are to be looked at at impact")
    let swayed: TracedSwing = tracedSwing { $0.faceOn = true; $0.sway = 0.35 }
    let swayMark: TimelineMark? = swayed.metrics.timelineMarks().first { $0.name == "Sway" }
    check(swayMark != nil && swayMark?.time == swayed.metrics.topTime, "face-on sway is marked at the top")
    var quick = SwingMetrics()
    quick.addressTime = 1; quick.topTime = 1.5; quick.impactTime = 1.9; quick.tempoRatio = 1.2
    check(quick.timelineMarks().isEmpty && FocusArea.tempo.moment(quick) == nil, "tempo is the whole swing, so it gets no mark")
    check(FocusArea.overTheTop.moment(quick) == 1.7, "the hand path is looked at halfway down")
    let ordered: [Double] = marks.map { $0.time }
    check(ordered == ordered.sorted(), "marks come in the order they happen")
    for mark in marks + (swayMark.map { [$0] } ?? []) {
        let words: String = (mark.name + " " + mark.headline).lowercased()
        check(!words.contains("left") && !words.contains("right"), "a mark never names a side")
    }
}

print("\n== The second 3D body model: its square, its answer, and a left-hander flipped ==")
do {
    typealias Maths = BodyModelMaths
    // Which numbers its screen shows: the older model's, and chest turn at the top.
    let second: [BodyNumber] = Kinematics.shown(faceOn: false, model: Pose3DTrack.secondModel)
    check(second == [.forwardBend, .pelvisTurnAtTop, .chestTurn], "down the line the second model also shows chest turn at the top")
    check(!second.contains(.pelvisTurnAtImpact) && !second.contains(.sideBend) && !second.contains(.sequence) && !second.contains(.chestMinusPelvis),
          "nothing at impact, no side bend and no sequence from it either")
    check(Kinematics.shown(faceOn: true, model: Pose3DTrack.secondModel).isEmpty, "face-on it shows no number")
    check(Kinematics.shown(faceOn: false, model: nil) == Kinematics.shown(faceOn: false), "a model saved before there were two is the phone's own")
    let old: Pose3DTrack? = try? JSONDecoder().decode(Pose3DTrack.self, from: Data("{\"frames\":[]}".utf8))
    check(old != nil && old?.model == nil, "a 3D model saved by an earlier version still opens")
    let kept: Data = (try? JSONEncoder().encode(Pose3DTrack(frames: [], model: Pose3DTrack.secondModel))) ?? Data()
    let again: Pose3DTrack? = try? JSONDecoder().decode(Pose3DTrack.self, from: kept)
    check(again?.model == Pose3DTrack.secondModel, "which model made it is saved with it")

    // The square the model is shown: around the hips, upright along the spine.
    func joint(_ x: Double, _ y: Double) -> JointPoint { JointPoint(x: x, y: y, c: 0.9) }
    var standing: [String: JointPoint] = [
        "leftHip": joint(0.48, 0.5), "rightHip": joint(0.52, 0.5), "leftShoulder": joint(0.46, 0.3), "rightShoulder": joint(0.54, 0.3),
        "leftAnkle": joint(0.47, 0.9), "rightAnkle": joint(0.53, 0.9), "nose": joint(0.5, 0.2)
    ]
    let upright: Maths.Square? = Maths.square(around: standing, width: 1000, height: 1000)
    let farthest: Double = (30.0 * 30.0 + 400.0 * 400.0).squareRoot()
    check(abs((upright?.cx ?? 0) - 500) < 1e-6 && abs((upright?.cy ?? 0) - 500) < 1e-6, "the square is centred on the hips")
    check(abs((upright?.angle ?? 9)) < 1e-9, "a golfer standing straight is shown as filmed")
    check(abs((upright?.size ?? 0) - 2 * farthest * 1.15 * 1.25) < 1e-6, "it reaches past the farthest joint, with room to spare")
    standing["leftShoulder"] = joint(0.66, 0.5 - 0.04)
    standing["rightShoulder"] = joint(0.74, 0.5 + 0.04)
    let lying: Maths.Square? = Maths.square(around: standing, width: 1000, height: 1000)
    check(abs((lying?.angle ?? 0) - Double.pi / 2) < 1e-9, "a spine lying toward one side has the square turned a quarter to stand it up")
    let top: (x: Double, y: Double) = lying?.pictured(u: 128, v: 0) ?? (0, 0)
    check(top.x > 500 + 100 && abs(top.y - 500) < 1e-6, "the top of the square is where the shoulders are")
    standing["leftHip"] = nil
    check(Maths.square(around: standing, width: 1000, height: 1000) == nil, "no hips, no square")
    let wide: Maths.Square? = Maths.square(around: ["leftHip": joint(0.4, 0.5), "rightHip": joint(0.6, 0.5), "leftShoulder": joint(0.4, 0.25),
                                                    "rightShoulder": joint(0.6, 0.25)], width: 1920, height: 1080)
    check(abs((wide?.cx ?? 0) - 960) < 1e-6 && abs((wide?.cy ?? 0) - 540) < 1e-6 && abs(wide?.angle ?? 9) < 1e-9, "a wide picture is counted in its own pixels")

    // Reading the answer. A made-up answer: every point at its own place, in the square and in metres.
    var marks: [Float] = [Float](repeating: 0, count: 39 * 5), metres: [Float] = [Float](repeating: 0, count: 39 * 3)
    for k in 0..<39 {
        marks[k * 5] = Float(40 + k * 4)
        marks[k * 5 + 1] = Float(200 - k * 3)
        metres[k * 3] = Float(k) * 0.01 - 0.2
        metres[k * 3 + 1] = Float(k) * 0.02 - 0.3
        metres[k * 3 + 2] = Float(k) * -0.005
    }
    let plain: Maths.Square = Maths.Square(cx: 600, cy: 800, size: 512, angle: 0)
    let asIs: Maths.Reading? = Maths.read(landmarks: marks, world: metres, in: plain, flipped: false)
    check(asIs?.pictured.count == 39 && asIs?.world.count == 39, "all 39 points are read")
    let twelve: (x: Double, y: Double) = asIs?.pictured[12] ?? (0, 0)
    check(abs(twelve.x - (600 + (88.0 - 128) * 2)) < 1e-6 && abs(twelve.y - (800 + (164.0 - 128) * 2)) < 1e-6, "a point in the square lands at its place in the picture")
    check(abs((asIs?.world[12][0] ?? 9) - (-0.08)) < 1e-6 && abs((asIs?.world[12][1] ?? 9) - (-0.06)) < 1e-6, "an upright square leaves the metres as they are")
    let wanted: Maths.Square? = Maths.square(middle: asIs?.pictured[33] ?? (0, 0), rim: asIs?.pictured[34] ?? (0, 0))
    check(asIs?.next != nil && asIs?.next == wanted, "the square for a second look comes from the model's own two marks")
    check(Maths.read(landmarks: [Float](marks.dropLast()), world: metres, in: plain, flipped: false) == nil
          && Maths.read(landmarks: marks, world: [Float](metres.dropLast()), in: plain, flipped: false) == nil, "an answer of the wrong length is not read")

    // Two chips' readings of one square, compared in the square's own pixels.
    var nudged: [Float] = marks
    nudged[12 * 5] += 3
    nudged[20 * 5 + 1] -= 4
    nudged[36 * 5] += 50
    let other: Maths.Reading? = Maths.read(landmarks: nudged, world: metres, in: plain, flipped: false)
    if let one = asIs, let two = other {
        check(Maths.apart(one, one, squareSize: plain.size) == 0, "a reading is no distance from itself")
        check(abs(Maths.apart(one, two, squareSize: plain.size) - 4) < 1e-6, "two readings are as far apart as their worst body point, in the square's pixels, whatever the square's size in the picture")
        let short: Maths.Reading = Maths.Reading(pictured: [], world: [], next: nil)
        check(Maths.apart(one, short, squareSize: plain.size) > 1e9, "a reading with points missing is as far apart as can be")
    } else { check(false, "the two readings should exist") }

    // A left-hander is shown flipped: the answer comes back flipped, with left and right changed over.
    let back: Maths.Reading? = Maths.read(landmarks: marks, world: metres, in: plain, flipped: true)
    let eleven: (x: Double, y: Double) = back?.pictured[11] ?? (0, 0)
    check(abs(eleven.x - (600 + ((256.0 - 88) - 128) * 2)) < 1e-6 && abs(eleven.y - twelve.y) < 1e-6,
          "flipped: what the model called the right shoulder is the left one, on the other side of the square")
    check(abs((back?.world[11][0] ?? 9) - 0.08) < 1e-6 && abs((back?.world[11][1] ?? 9) - (-0.06)) < 1e-6 && abs((back?.world[11][2] ?? 9) - (-0.06)) < 1e-6,
          "flipped: its metres are mirrored across, not up or away")
    check(abs((back?.pictured[0].x ?? 0) - (600 + ((256.0 - 40) - 128) * 2)) < 1e-6, "flipped: the nose has no pair and only changes side")
    var paired: Set<Int> = []
    for (l, r) in Maths.mirrorPairs { paired.insert(l); paired.insert(r) }
    check(paired.count == 32 && paired.allSatisfy { $0 >= 1 && $0 <= 32 }, "every point of the body but the nose has its pair")

    // A leaning square: the model's across and down are the square's, so they are turned back.
    let quarter: Maths.Square = Maths.Square(cx: 600, cy: 800, size: 512, angle: Double.pi / 2)
    var one: [Float] = [Float](repeating: 0, count: 39 * 3)
    one[0] = 1
    let turned: Maths.Reading? = Maths.read(landmarks: marks, world: one, in: quarter, flipped: false)
    check(abs(turned?.world[0][0] ?? 9) < 1e-6 && abs((turned?.world[0][1] ?? 9) - 1) < 1e-6, "in a square turned a quarter, the model's across is the picture's down")

    // The whole way, with a made-up swing: the figure the app would draw from the model's
    // answer measures like the swing itself, and a left-hander's (shown flipped) like its mirror image.
    let swing: Pose3DTrack = Synthetic3D.track(address: 1.0, top: 1.9, impact: 2.2)
    let order: [(Int, String)] = [(11, "leftShoulder"), (12, "rightShoulder"), (13, "leftElbow"), (14, "rightElbow"), (15, "leftWrist"),
                                  (16, "rightWrist"), (23, "leftHip"), (24, "rightHip"), (25, "leftKnee"), (26, "rightKnee"),
                                  (27, "leftAnkle"), (28, "rightAnkle")]
    func through(_ track: Pose3DTrack, flipped: Bool) -> Pose3DTrack {
        var frames: [Pose3DFrame] = []
        for frame in track.frames {
            // What the model would say: its own directions (y down, z away), and for a
            // left-hander the mirror image, because that is what it was shown.
            var said: [Float] = [Float](repeating: 0, count: 39 * 3)
            for (index, name) in order {
                guard let p = frame.joints[name] else { continue }
                var slot: Int = index
                if flipped, let pair = Maths.mirrorPairs.first(where: { $0.0 == index || $0.1 == index }) { slot = pair.0 == index ? pair.1 : pair.0 }
                said[slot * 3] = flipped ? -p[0] : p[0]
                said[slot * 3 + 1] = -p[1]
                said[slot * 3 + 2] = -p[2]
            }
            // Ears either side of the head, for the figure's head.
            if let head = frame.joints["centerHead"] {
                for ear in [7, 8] {
                    said[ear * 3] = flipped ? -head[0] : head[0]
                    said[ear * 3 + 1] = -head[1]
                    said[ear * 3 + 2] = -head[2]
                }
            }
            guard let reading = Maths.read(landmarks: marks, world: said, in: plain, flipped: flipped) else { continue }
            frames.append(Pose3DFrame(t: frame.t, joints: Maths.joints(reading.world)))
        }
        return Pose3DTrack(frames: frames, model: Pose3DTrack.secondModel)
    }
    func atTop(_ track: Pose3DTrack) -> BodyAngles {
        let index: Int? = track.index(nearest: 1.9)
        return Kinematics.angles(track, at: index ?? 0, sign: Kinematics.turnSign(track, topIndex: index))
    }
    let straight: Pose3DTrack = through(swing, flipped: false)
    let real: BodyAngles = atTop(swing), read: BodyAngles = atTop(straight)
    print("  through the model's directions and back: chest \(fmt(read.chestTurn ?? -1, 1))°, pelvis \(fmt(read.pelvisTurn ?? -1, 1))°, bend \(fmt(read.chestBend ?? -1, 1))° (the swing itself: \(fmt(real.chestTurn ?? -1, 1)), \(fmt(real.pelvisTurn ?? -1, 1)), \(fmt(real.chestBend ?? -1, 1)))")
    check(straight.frames.count == swing.frames.count, "every picture gives a figure")
    check(abs((read.chestTurn ?? 0) - (real.chestTurn ?? 99)) < 0.01 && abs((read.pelvisTurn ?? 0) - (real.pelvisTurn ?? 99)) < 0.01
          && abs((read.chestBend ?? 0) - (real.chestBend ?? 99)) < 0.01, "the figure from the model's answer measures like the swing")
    var whole: Bool = true
    for frame in straight.frames {
        for (from, to) in Pose3DTrack.bones where frame.joints[from]?.count != 3 || frame.joints[to]?.count != 3 { whole = false }
    }
    check(whole, "every line of the figure has both its joints")
    let crown: Float = straight.frames[0].joints["topHead"]?[1] ?? 0, head: Float = straight.frames[0].joints["centerHead"]?[1] ?? 0
    check(crown > head && head > (straight.frames[0].joints["centerShoulder"]?[1] ?? 9), "the top of the head is above the ears, and the ears above the shoulders")
    // Feet and hands come from the model's own points for them.
    var parts: [[Double]] = [[Double]](repeating: [0, 0, 0], count: 39)
    parts[23] = [-0.1, 0, 0]; parts[24] = [0.1, 0, 0]
    parts[27] = [-0.1, 0.8, 0]; parts[29] = [-0.1, 0.85, 0.05]; parts[31] = [-0.1, 0.86, -0.15]
    parts[15] = [0.2, -0.1, -0.3]; parts[17] = [0.2, -0.02, -0.34]; parts[19] = [0.2, -0.02, -0.30]
    let ends: [String: [Float]] = Maths.joints(parts)
    let toe: [Float] = ends["leftToe"] ?? [], heel: [Float] = ends["leftHeel"] ?? [], palm: [Float] = ends["leftHand"] ?? []
    check(toe.count == 3 && heel.count == 3 && abs(toe[1] - (-0.86)) < 1e-6 && abs(toe[2] - 0.15) < 1e-6 && abs(heel[2] - (-0.05)) < 1e-6,
          "the figure has feet: heel and toe below the ankle, the toe nearer the camera when the model says so")
    check(palm.count == 3 && abs(palm[1] - 0.02) < 1e-6 && abs(palm[2] - 0.32) < 1e-6, "and hands: the middle of the knuckles")
    check(Pose3DTrack.endings.allSatisfy { ends[$0.0]?.count == 3 && ends[$0.1]?.count == 3 }, "every foot and hand line has both its ends")
    let demoFrame: Pose3DFrame = swing.frames[0]
    check(Pose3DTrack.endings.allSatisfy { demoFrame.joints[$0.0]?.count == 3 && demoFrame.joints[$0.1]?.count == 3 }, "the made-up swing has feet and hands too")
    let demoToe: Float = demoFrame.joints["leftToe"]?[0] ?? 0, demoHeel: Float = demoFrame.joints["leftHeel"]?[0] ?? 0
    check(demoToe > demoHeel && (demoFrame.joints["leftToe"]?[1] ?? 0) < (demoFrame.joints["leftAnkle"]?[1] ?? 0), "its toes point toward the ball, under the ankles")

    let shoulder: [Float] = straight.frames[10].joints["leftShoulder"] ?? [], given: [Float] = swing.frames[10].joints["leftShoulder"] ?? []
    check(shoulder.count == 3 && given.count == 3 && abs(shoulder[0] - given[0]) < 1e-5 && abs(shoulder[1] - given[1]) < 1e-5 && abs(shoulder[2] - given[2]) < 1e-5,
          "up is up and toward the camera is toward the camera again")

    // The left-hander: the same swing as its mirror image. Shown flipped, the model sees the
    // swing above; flipped back, it has to be the mirror image again.
    var mirror: Pose3DTrack = swing
    for i in mirror.frames.indices {
        var joints: [String: [Float]] = [:]
        for (name, p) in swing.frames[i].joints {
            var other: String = name
            if name.hasPrefix("left") { other = "right" + name.dropFirst(4) } else if name.hasPrefix("right") { other = "left" + name.dropFirst(5) }
            joints[other] = [-p[0], p[1], p[2]]
        }
        mirror.frames[i].joints = joints
    }
    let flippedBack: Pose3DTrack = through(mirror, flipped: true)
    // What the model was shown for the left-hander is the right-hander's swing itself.
    let lefty: BodyAngles = atTop(flippedBack), leftyTrue: BodyAngles = atTop(mirror)
    print("  the same swing left-handed: chest \(fmt(lefty.chestTurn ?? -1, 1))°, pelvis \(fmt(lefty.pelvisTurn ?? -1, 1))°, bend \(fmt(lefty.chestBend ?? -1, 1))°")
    check(abs((lefty.chestTurn ?? 0) - (real.chestTurn ?? 99)) < 0.01 && abs((lefty.pelvisTurn ?? 0) - (real.pelvisTurn ?? 99)) < 0.01
          && abs((lefty.chestBend ?? 0) - (real.chestBend ?? 99)) < 0.01, "a left-hander's swing reads the same turn and bend as its right-handed image")
    check(abs((leftyTrue.chestTurn ?? 0) - (lefty.chestTurn ?? 99)) < 0.01, "and as the left-handed swing itself")
    let lead: [Float] = flippedBack.frames[20].joints["leftShoulder"] ?? [], was: [Float] = mirror.frames[20].joints["leftShoulder"] ?? []
    check(lead.count == 3 && was.count == 3 && abs(lead[0] - was[0]) < 1e-5 && abs(lead[2] - was[2]) < 1e-5,
          "the left-hander's figure is the left-hander, not the flipped picture")

    // Steadying: half-way to the line between the pictures either side.
    func still(_ t: Double, _ x: Float) -> Pose3DFrame { Pose3DFrame(t: t, joints: ["leftWrist": [x, 0, 0], "root": [0, 0, 0]]) }
    let shaky: [Pose3DFrame] = [still(0, 0), still(0.1, 1), still(0.2, 0), still(0.3, 1), still(0.4, 0)]
    let calmer: [Pose3DFrame] = Maths.steadied(shaky)
    check(abs((calmer[1].joints["leftWrist"]?[0] ?? 9) - 0.5) < 1e-6 && abs((calmer[2].joints["leftWrist"]?[0] ?? 9) - 0.5) < 1e-6, "a joint that shakes is moved half-way to its neighbours' line")
    check(calmer[0].joints["leftWrist"]?[0] == 0 && calmer[4].joints["leftWrist"]?[0] == 0 && calmer.count == 5, "the first and last pictures are left alone")
    let even: [Pose3DFrame] = [still(0, 0), still(0.1, 1), still(0.3, 3), still(0.4, 4)]
    let same: [Pose3DFrame] = Maths.steadied(even)
    check(abs((same[1].joints["leftWrist"]?[0] ?? 9) - 1) < 1e-5 && abs((same[2].joints["leftWrist"]?[0] ?? 9) - 3) < 1e-5, "a joint moving steadily is not held back, even when the pictures are unevenly spaced")
    var gap: [Pose3DFrame] = shaky
    gap[2].joints["leftWrist"] = nil
    check(Maths.steadied(gap)[1].joints["leftWrist"]?[0] == 1, "a joint a neighbour lacks is left as it is")
    check(Maths.steadied([still(0, 0), still(0.1, 1)]).count == 2, "two pictures are too few to steady")
    let steadySwing: Pose3DTrack = Pose3DTrack(frames: Maths.steadied(straight.frames), model: Pose3DTrack.secondModel)
    let after: BodyAngles = atTop(steadySwing)
    check(abs((after.chestTurn ?? 0) - (real.chestTurn ?? 99)) < 2 && abs((after.pelvisTurn ?? 0) - (real.pelvisTurn ?? 99)) < 2, "steadying a smooth swing changes its turn at the top by under 2 degrees")
}

print("\n== The turn at the top, taken from the whole backswing ==")
do {
    // A body of two lines, hips and shoulders, each turned as told at each moment.
    func turning(pelvis: (Double) -> Double, chest: (Double) -> Double, sparse: Bool = false) -> Pose3DTrack {
        var frames: [Pose3DFrame] = []
        let times: [Double] = Pose3DTrack.sampleTimes(address: 0, top: 0.9, impact: 1.2).filter { $0 <= 1.2 }
        for (k, t) in times.enumerated() where !sparse || k < 2 {
            func line(_ degrees: Double, y: Float, half: Float) -> [[Float]] {
                let r: Double = degrees * Double.pi / 180
                let x: Float = Float(cos(r)) * half, z: Float = Float(sin(r)) * half
                return [[-x, y, -z], [x, y, z]]
            }
            let hips: [[Float]] = line(pelvis(t), y: 0, half: 0.15)
            let shoulders: [[Float]] = line(chest(t), y: 0.5, half: 0.2)
            frames.append(Pose3DFrame(t: t, joints: ["leftHip": hips[0], "rightHip": hips[1],
                                                     "leftShoulder": shoulders[0], "rightShoulder": shoulders[1]]))
        }
        return Pose3DTrack(frames: frames, model: Pose3DTrack.secondModel)
    }
    // Round to `most` at the top (0.9 s), then back and through to a little open at impact.
    func swung(_ most: Double) -> (Double) -> Double {
        return { t in t <= 0.9 ? most * sin(Double.pi / 2 * t / 0.9) : most * (1 - (t - 0.9) / 0.3 * 1.3) }
    }
    func top(_ track: Pose3DTrack, topTime: Double = 0.9) -> Kinematics.TopTurn {
        let sign: Double = Kinematics.turnSign(track, topIndex: track.index(nearest: topTime))
        return Kinematics.topTurn(track, topTime: topTime, impactTime: 1.2, sign: sign)
    }
    func single(_ track: Pose3DTrack, topTime: Double = 0.9) -> Double {
        let index: Int = track.index(nearest: topTime) ?? 0
        return Kinematics.angles(track, at: index, sign: Kinematics.turnSign(track, topIndex: index)).chestTurn ?? -999
    }

    let plain: Pose3DTrack = turning(pelvis: swung(45), chest: swung(100))
    let read: Kinematics.TopTurn = top(plain)
    print("  a swing turned 100 and 45 at the top reads \(fmt(read.chest ?? -1, 1)) and \(fmt(read.pelvis ?? -1, 1))")
    check(abs((read.chest ?? 0) - 100) < 2 && abs((read.pelvis ?? 0) - 45) < 1, "a clean swing reads what it turned")
    check(read.doubt == nil, "and is not doubted")

    // One picture misread at the very top: the single picture is wrong, the whole backswing is not.
    let topAt: Double = plain.frames[plain.index(nearest: 0.9) ?? 0].t
    let dipped: Pose3DTrack = turning(pelvis: swung(45), chest: { t in abs(t - topAt) < 1e-6 ? 30 : swung(100)(t) })
    print("  with the top picture misread as 30: one picture says \(fmt(single(dipped), 0)), the whole backswing \(fmt(top(dipped).chest ?? -1, 0))")
    check(single(dipped) < 40, "the picture at the top moment alone gives the misreading")
    check(abs((top(dipped).chest ?? 0) - 100) < 3, "the whole backswing still gives the turn")

    // One wild picture half-way back does not become the answer.
    let wildAt: Double = plain.frames[10].t
    let wild: Pose3DTrack = turning(pelvis: swung(45), chest: { t in abs(t - wildAt) < 1e-6 ? 170 : swung(100)(t) })
    check((top(wild).chest ?? 999) < 103, "one wild picture is not taken for the most turn")

    // The 2D tracking's top a tenth of a second late: the chest is already on its way back.
    print("  with the top moment a tenth late: one picture says \(fmt(single(plain, topTime: 1.0), 0)), the whole backswing \(fmt(top(plain, topTime: 1.0).chest ?? -1, 0))")
    check(single(plain, topTime: 1.0) < 70, "a late top moment costs the single picture a third of the turn")
    check(abs((top(plain, topTime: 1.0).chest ?? 0) - 100) < 2, "and costs the whole backswing nothing")

    // The same swing made the other way round (a left-hander's) reads the same.
    let other: Pose3DTrack = turning(pelvis: { -swung(45)($0) }, chest: { -swung(100)($0) })
    check(abs((top(other).chest ?? 0) - (read.chest ?? 99)) < 1e-6 && abs((top(other).pelvis ?? 0) - (read.pelvis ?? 99)) < 1e-6,
          "a swing turned the other way reads the same")

    // Chest and hips as one block: the models' known mistake, so no turn is to be shown.
    let block: Kinematics.TopTurn = top(turning(pelvis: swung(40), chest: swung(48)))
    check(block.doubt == .oneBlock, "a chest only 8 degrees further round than the hips is the one-block mistake")
    let narrow: Kinematics.TopTurn = top(turning(pelvis: swung(45), chest: swung(75)))
    check(narrow.doubt == nil, "a chest 30 further round than the hips is a reading")
    check(Kinematics.oneBlockBelow == 25, "the line between them is 25 degrees")

    // A turn further than a body goes: the model lost the golfer, so no turn either.
    check(top(turning(pelvis: swung(50), chest: swung(160))).doubt == .beyondABody, "a chest turned 160 is further than a body goes")
    check(top(turning(pelvis: swung(95), chest: swung(125))).doubt == .beyondABody, "so are hips turned 95")
    check(top(turning(pelvis: swung(300), chest: swung(310))).doubt == .beyondABody, "a reading that ran away is that, not one block")
    check(top(turning(pelvis: swung(60), chest: swung(125))).doubt == nil, "a big turn a flexible golfer can make is a reading")

    // The made-up figure of the demo swings (screenshot 18) must show its turn.
    let demo: Pose3DTrack = Synthetic3D.track(address: 1.0, top: 1.9, impact: 2.2)
    let demoSign: Double = Kinematics.turnSign(demo, topIndex: demo.index(nearest: 1.9))
    let demoTurn: Kinematics.TopTurn = Kinematics.topTurn(demo, topTime: 1.9, impactTime: 2.2, sign: demoSign)
    let demoSingle: BodyAngles = Kinematics.angles(demo, at: demo.index(nearest: 1.9) ?? 0, sign: demoSign)
    print("  the demo figure: chest \(fmt(demoTurn.chest ?? -1, 0)), hips \(fmt(demoTurn.pelvis ?? -1, 0)) (one picture: \(fmt(demoSingle.chestTurn ?? -1, 0)) and \(fmt(demoSingle.pelvisTurn ?? -1, 0)))")
    check(demoTurn.doubt == nil && abs((demoTurn.chest ?? 0) - (demoSingle.chestTurn ?? 99)) < 3, "the demo figure's turn is shown, and is what its top picture has")

    let few: Kinematics.TopTurn = top(turning(pelvis: swung(45), chest: swung(100), sparse: true))
    check(few.chest == nil && few.pelvis == nil && few.doubt == nil, "two pictures are not a backswing: no turn, and no verdict on it")
}

print("\n== A picture that moves part-way, and club steepening shown without a verdict ==")
do {
    /// The same clip with everything after `time` made bigger about the middle of the picture,
    /// as a screen recording does when the buttons over it hide.
    func zoomed(_ track: PoseTrack, by scale: Double, from time: Double, until end: Double = .infinity) -> PoseTrack {
        var out: PoseTrack = track
        for i in out.frames.indices where out.frames[i].t >= time && out.frames[i].t < end {
            for (name, joint) in out.frames[i].joints {
                out.frames[i].joints[name] = JointPoint(x: 0.5 + (joint.x - 0.5) * scale, y: 0.5 + (joint.y - 0.5) * scale, c: joint.c)
            }
        }
        return out
    }
    var g = SyntheticSwing()
    g.fps = 60
    let made: (PoseTrack, SyntheticSwing.Truth) = g.make()
    let track: PoseTrack = made.0
    let truth: SyntheticSwing.Truth = made.1
    let steady: SwingMetrics = SwingAnalyzer(track: track, leftHanded: false).analyze()
    check(!steady.pictureMoved && steady.pictureMovedNote == nil, "a steady clip is not said to have moved")
    check((steady.feetMovePct ?? 99) < 5, "planted feet read as still, got \(steady.feetMovePct ?? -1)")
    check(steady.headRisePct != nil && steady.hipDriftPct != nil, "a steady clip keeps its head and hip readings")

    // A tenth bigger from just after the takeaway: what the first screen recording did.
    let early: PoseTrack = zoomed(track, by: 1.1, from: truth.takeaway + 0.1)
    let moved: SwingMetrics = SwingAnalyzer(track: early, leftHanded: false).analyze()
    print("  zoom by a tenth: feet seem to move \(fmt(moved.feetMovePct ?? -1, 0))% of the torso (steady clip \(fmt(steady.feetMovePct ?? -1, 0))%), body \(fmt(moved.sizeChangePct ?? -1, 0))% bigger all over (steady clip \(fmt(steady.sizeChangePct ?? -1, 0))%)")
    check((steady.sizeChangePct ?? 99) < 2, "a steady golfer's shins, thighs and torso do not all change size together")
    check(moved.pictureMoved, "a clip that zooms by a tenth part-way is noticed")
    check(moved.headRisePct == nil && moved.headMoveImpactPct == nil && moved.hipDriftPct == nil && moved.hipLiftPct == nil
          && moved.handPathShiftPct == nil, "head, hip and hand positions are left out of a clip that moved")
    check(!moved.findings.contains { $0.title.lowercased().contains("head") || $0.title.contains("Early extension") || $0.title.contains("Hips") },
          "no remark about head or hips comes from a clip that moved")
    check(moved.findings.contains { $0.title == "The picture moved during this swing" && $0.drill == nil }, "the golfer is told the picture moved")
    check(moved.pictureMovedNote != nil, "the scorecard says why lines are missing")
    check(abs((moved.tempoRatio ?? 0) - (steady.tempoRatio ?? 9)) < 0.15, "tempo is still measured")
    check(moved.spineAngleAddress != nil && abs((moved.postureChange ?? 99) - (steady.postureChange ?? 0)) < 2, "angles are still measured, and unchanged by a zoom")
    check(FocusArea.head.row(moved) == nil && FocusArea.earlyExtension.row(moved) == nil && FocusArea.posture.row(moved) != nil,
          "the scorecard drops the position lines and keeps posture")

    // Late in the downswing, and the other way.
    let late: SwingMetrics = SwingAnalyzer(track: zoomed(track, by: 0.9, from: truth.top + 0.05), leftHanded: false).analyze()
    check(late.pictureMoved, "a clip that shrinks during the downswing is noticed too")
    // One bad look at the feet is not the picture moving.
    let blip: SwingMetrics = SwingAnalyzer(track: zoomed(track, by: 1.1, from: truth.top, until: truth.top + 0.04), leftHanded: false).analyze()
    check(!blip.pictureMoved && blip.headRisePct != nil, "a blip of a few pictures does not count as the picture moving")
    // A left-hander's clip (the mirror image) is treated the same.
    var mirror: PoseTrack = early
    for i in mirror.frames.indices {
        for (name, joint) in mirror.frames[i].joints { mirror.frames[i].joints[name] = JointPoint(x: 1 - joint.x, y: joint.y, c: joint.c) }
    }
    let lefty: SwingMetrics = SwingAnalyzer(track: mirror, leftHanded: true).analyze()
    check(lefty.pictureMoved && abs((lefty.feetMovePct ?? 0) - (moved.feetMovePct ?? 99)) < 0.5
          && abs((lefty.sizeChangePct ?? 0) - (moved.sizeChangePct ?? 99)) < 0.5, "the mirror image reads the same amount of movement")
    // A camera knocked sideways: the feet go with it and nothing changes size.
    var knocked: PoseTrack = track
    for i in knocked.frames.indices where knocked.frames[i].t >= truth.top {
        for (name, joint) in knocked.frames[i].joints { knocked.frames[i].joints[name] = JointPoint(x: joint.x + 0.12, y: joint.y, c: joint.c) }
    }
    let bumped: SwingMetrics = SwingAnalyzer(track: knocked, leftHanded: false).analyze()
    check(bumped.pictureMoved && (bumped.sizeChangePct ?? 99) < 2 && bumped.headRisePct == nil, "a camera knocked sideways is noticed from the feet alone")
    check(bumped.findings.contains { $0.detail.contains("camera that was knocked") }, "and is described as the camera moving, not as a zoom")
    check(moved.findings.contains { $0.detail.contains("recording of the screen") }, "a zoom is described as the picture changing size")
    // A face-on clip that moved still counts as face-on.
    var face = SyntheticSwing()
    face.fps = 60
    face.faceOn = true
    let faceMade: (PoseTrack, SyntheticSwing.Truth) = face.make()
    let faceMoved: SwingMetrics = SwingAnalyzer(track: zoomed(faceMade.0, by: 1.1, from: faceMade.1.takeaway + 0.1), leftHanded: false, faceOn: true).analyze()
    check(faceMoved.pictureMoved && faceMoved.swayPct == nil && faceMoved.filmedFaceOn, "a face-on clip that moved loses sway and is still known to be face-on")
    let words: String = (moved.findings.first { $0.title.contains("picture moved") }?.detail ?? "").lowercased()
    check(!words.contains(" left ") && !words.contains(" right "), "the note about the picture names no side")

    // Club steepening: a number, never a remark.
    var club = SwingMetrics()
    club.addressTime = 1; club.topTime = 1.9; club.impactTime = 2.2
    club.shaftSteepeningDeg = 29
    let row: ScoreRow? = FocusArea.clubPlane.row(club)
    check(row?.severity == .good && row?.headline == "Club steeper coming down", "29 degrees steeper is shown and not marked down")
    check(FocusArea.clubPlane.outsideRange(club) == .good, "club steepening never counts as outside the range")
    check(club.timelineMarks().isEmpty, "and gets no mark on the timeline")
    check(Reference.clubSteepening.severity(60) == .good, "there is no limit on club steepening until one is measured")
    club.shaftSteepeningDeg = -12
    check(FocusArea.clubPlane.row(club)?.headline == "Club shallower coming down", "a shallower shaft is described as such")
}

// MARK: The ball's launch, on made-up shots
//
// A ball of known speed and direction is flown as a real one flies and drawn into pictures
// as a phone would record it; the app's finder and sums must give the shot back. This shows
// the sums are right. It does not show a phone's video is good enough for them: no real
// shot has been measured.

func madeUpShot(_ configure: (inout SyntheticBall) -> Void) -> SyntheticBall {
    var shot = SyntheticBall()
    shot.width = 540
    shot.height = 960
    configure(&shot)
    shot.fly()
    return shot
}

do {
    print("\nThe ball's launch")

    // The sums alone, given exactly where the ball is in each picture.
    let exact: SyntheticBall = madeUpShot { $0.lift = BallFlight.lift * 62 * 62 }
    var seenAt: [BallSighting] = []
    for frame in 73...96 {
        let t: Double = Double(frame) / exact.fps
        if let s = exact.seen(exact.position(after: t - exact.impact)) { seenAt.append(BallSighting(t: t, x: s.x, y: s.y)) }
    }
    let exactFit: BallFlight.Fit? = BallFlight.fit(rest: exact.rest, sightings: seenAt, picture: exact.picture, camera: exact.camera,
                                                   faceOn: false, earliest: 0.29, latest: seenAt[0].t)
    let exactLaunch: BallLaunch? = exactFit.flatMap { BallFlight.launch(from: $0, rest: exact.rest, picture: exact.picture, camera: exact.camera, faceOn: false, golferSide: -1) }
    check(exactLaunch != nil, "the sums find a flight in exact sightings")
    if let l = exactLaunch {
        print("  exact sightings: speed \(fmt(l.speed ?? 0, 1)) of 62, launch \(fmt(l.launchAngle ?? 0)) of 14, start \(fmt(l.startDirection ?? 0)) of 2, impact \(fmt(l.impactTime, 4)) of 0.3")
        check(abs((l.speed ?? 0) - 62) < 0.6, "exact sightings give the speed back within 1%")
        check(abs((l.launchAngle ?? 0) - 14) < 0.2, "and the launch angle within a fifth of a degree")
        check(abs((l.startDirection ?? 0) - 2) < 0.1, "and the start direction within a tenth")
        check(abs(l.impactTime - 0.3) < 0.0006, "and the moment of the strike within a thousandth of a second")
        check(abs(l.distance - 4.2) < 0.15, "and how far away the ball is")
    }

    // Down the line, from pictures.
    let iron: SyntheticBall = madeUpShot { _ in }
    let ironSeen = iron.measured(seconds: 0.45)
    check(ironSeen.rest != nil, "the ball at rest is found without a tap")
    if let r = ironSeen.rest {
        let off: Double = ((r.x - iron.rest.x) * (r.x - iron.rest.x) + (r.y - iron.rest.y) * (r.y - iron.rest.y)).squareRoot()
        check(off < 0.5, "to within half a pixel (\(fmt(off)))")
        check(abs(r.diameter / iron.rest.diameter - 1) < 0.04, "and its width within 4% (\(fmt(r.diameter)) of \(fmt(iron.rest.diameter)))")
    }
    check(ironSeen.launch != nil, "down the line: the launch is measured from pictures")
    if let l = ironSeen.launch {
        print("  down the line, 7 iron: speed \(fmt(l.speed ?? 0, 1)) of 62, launch \(fmt(l.launchAngle ?? 0, 1)) of 14, start \(fmt(l.startDirection ?? 0)) of 2, curve \(fmt(l.curve ?? 0)), followed \(fmt(l.followedFor)) s in \(l.sightings) pictures")
        check(abs((l.speed ?? 0) / 62 - 1) < 0.04, "speed within 4%")
        check(abs((l.launchAngle ?? 0) - 14) < 1.2, "launch angle within 1.2 degrees")
        check(abs((l.startDirection ?? 0) - 2) < 0.4, "start direction within 0.4 of a degree, to the far side")
        check(abs(l.curve ?? 9) < 0.4, "a straight shot shows no curve")
        check(l.sightings >= 20 && !l.speedIsRough && l.cameraMeasured, "from twenty or more pictures, not marked rough")
    }

    // The same shot by a left-hander: the mirror image. Every number must read the same.
    let lefty: SyntheticBall = madeUpShot {
        $0.golferSide = 1
        $0.startDirection = -2
        $0.ball = BallFlight.V3(-0.45, -1.1, 4.2)
    }
    let leftySeen = lefty.measured(seconds: 0.45)
    check(leftySeen.launch != nil, "a left-hander's shot is measured")
    if let l = leftySeen.launch, let r = ironSeen.launch {
        check(abs((l.speed ?? 0) - (r.speed ?? 9)) < 0.5, "left-hander: the same speed (\(fmt(l.speed ?? 0, 1)) and \(fmt(r.speed ?? 0, 1)))")
        check(abs((l.startDirection ?? 0) - (r.startDirection ?? 9)) < 0.15, "left-hander: the far side is still positive (\(fmt(l.startDirection ?? 0)) and \(fmt(r.startDirection ?? 0)))")
        check(abs((l.launchAngle ?? 0) - (r.launchAngle ?? 9)) < 0.2, "left-hander: the same launch angle")
    }

    // Spin the sums do not know about: more lift than they allow for, and less.
    for spin in [9.0, 24.0] {
        let spun: SyntheticBall = madeUpShot { $0.lift = spin }
        let seen = spun.measured(seconds: 0.2)
        let speed: Double = seen.launch?.speed ?? 0
        let angle: Double = seen.launch?.launchAngle ?? 0
        print("  lift \(Int(spin)) m/s2 (the sums assume \(fmt(BallFlight.lift * 62 * 62, 0))): speed \(fmt(speed, 1)) of 62, launch \(fmt(angle, 1)) of 14")
        check(abs(speed / 62 - 1) < 0.06 && abs(angle - 14) < 1.6, "a ball with unusual spin still reads within 6% and 1.6 degrees")
    }

    // A ball that curves away from the golfer, for either hand.
    let slice: SyntheticBall = madeUpShot { $0.sideways = 7; $0.startDirection = 1 }
    let sliceSeen = slice.measured(seconds: 0.5)
    let sliceLeft: SyntheticBall = madeUpShot {
        $0.sideways = -7
        $0.startDirection = -1
        $0.golferSide = 1
        $0.ball = BallFlight.V3(-0.45, -1.1, 4.2)
    }
    let sliceLeftSeen = sliceLeft.measured(seconds: 0.5)
    print("  curving away: \(fmt(sliceSeen.launch?.curve ?? 0)) degrees in \(fmt(sliceSeen.launch?.followedFor ?? 0)) s; left-hander \(fmt(sliceLeftSeen.launch?.curve ?? 0))")
    check((sliceSeen.launch?.curve ?? 0) > 0.6, "a ball curving away from the golfer reads as away")
    check(abs((sliceLeftSeen.launch?.curve ?? 0) - (sliceSeen.launch?.curve ?? 9)) < 0.15, "and the same for a left-hander")
    check(abs((sliceSeen.launch?.startDirection ?? 9) - 1) < 0.5, "its start direction is still read from before it curved")
    let curveLine: String = sliceSeen.launch.map { BallFlight.lines($0).first { $0.title == "Curve" }?.value ?? "" } ?? ""
    check(curveLine == "away from you", "the curve is worded 'away from you' (\(curveLine))")
    let hook: SyntheticBall = madeUpShot { $0.sideways = -7 }
    let hookLine: String = hook.measured(seconds: 0.5).launch.map { BallFlight.lines($0).first { $0.title == "Curve" }?.value ?? "" } ?? ""
    check(hookLine == "toward you", "and the other way 'toward you' (\(hookLine))")

    // Sunshine, as on the first real clips: only part of the ball is lit, the rest darker
    // than the grass. Its width must still come out right, or every speed would be wrong.
    let sunny: SyntheticBall = madeUpShot { $0.sunlit = true }
    let sunnySeen = sunny.measured(seconds: 0.2)
    print("  a sunlit ball: width \(fmt(sunnySeen.rest?.diameter ?? 0)) of \(fmt(sunny.rest.diameter)), speed \(fmt(sunnySeen.launch?.speed ?? 0, 1)) of 62, launch \(fmt(sunnySeen.launch?.launchAngle ?? 0, 1)) of 14, start \(fmt(sunnySeen.launch?.startDirection ?? 0)) of 2")
    check(abs((sunnySeen.rest?.diameter ?? 0) / sunny.rest.diameter - 1) < 0.07, "a half-lit ball's width is within 7%")
    check(abs((sunnySeen.launch?.speed ?? 0) / 62 - 1) < 0.07 && abs((sunnySeen.launch?.launchAngle ?? 0) - 14) < 1.2
          && abs((sunnySeen.launch?.startDirection ?? 0) - 2) < 0.4, "and its launch is measured as in flat light")

    // Things knocked about at impact that then lie still (a tee, a divot) are not the ball.
    let messy: SyntheticBall = madeUpShot { $0.debris = 6 }
    let messySeen = messy.measured(seconds: 0.2)
    print("  with six specks left lying after impact: speed \(fmt(messySeen.launch?.speed ?? 0, 1)) of 62, start \(fmt(messySeen.launch?.startDirection ?? 0)) of 2")
    check(abs((messySeen.launch?.speed ?? 0) / 62 - 1) < 0.04 && abs((messySeen.launch?.startDirection ?? 0) - 2) < 0.4,
          "what lies still after impact is not taken for the ball")

    // Sixty pictures a second, as an imported clip often is: fewer sightings, still a launch.
    let slowCamera: SyntheticBall = madeUpShot { $0.fps = 60; $0.exposure = 1.0 / 500 }
    let slowSeen = slowCamera.measured(seconds: 0.3)
    print("  at 60 pictures a second: speed \(fmt(slowSeen.launch?.speed ?? 0, 1)) of 62, launch \(fmt(slowSeen.launch?.launchAngle ?? 0, 1)) of 14 in \(slowSeen.launch?.sightings ?? 0) pictures")
    check(abs((slowSeen.launch?.speed ?? 0) / 62 - 1) < 0.06 && abs((slowSeen.launch?.launchAngle ?? 0) - 14) < 1.5 && (slowSeen.launch?.sightings ?? 0) >= 4,
          "sixty pictures a second still gives a launch, from four or more sightings")

    // A clip filmed on its side, down the line: the ball crosses the strips the phone reads,
    // so the speed is marked rough there, as it is face-on in an upright picture.
    var sideways = SyntheticBall()
    sideways.width = 960
    sideways.height = 540
    sideways.ball = BallFlight.V3(0.45, -1.1, 4.2)
    sideways.fly()
    let sidewaysSeen = sideways.measured(seconds: 0.2)
    check(sidewaysSeen.launch?.speedIsRough == true && abs((sidewaysSeen.launch?.speed ?? 0) / 62 - 1) < 0.05,
          "a down-the-line clip filmed on its side is measured, with its speed marked rough (\(fmt(sidewaysSeen.launch?.speed ?? 0, 1)))")

    // A driver with a bright club head going by, a phone that leans, and a full-size picture.
    let driver: SyntheticBall = madeUpShot {
        $0.speed = 72; $0.launchAngle = 11; $0.startDirection = -3; $0.lift = 16; $0.clubHead = 215; $0.impact = 0.3017
    }
    let driverSeen = driver.measured(seconds: 0.2)
    print("  driver, bright club head: speed \(fmt(driverSeen.launch?.speed ?? 0, 1)) of 72, launch \(fmt(driverSeen.launch?.launchAngle ?? 0, 1)) of 11, start \(fmt(driverSeen.launch?.startDirection ?? 0)) of -3")
    check(abs((driverSeen.launch?.speed ?? 0) / 72 - 1) < 0.04 && abs((driverSeen.launch?.launchAngle ?? 0) - 11) < 1.2
          && abs((driverSeen.launch?.startDirection ?? 0) + 3) < 0.4, "the club head going by is not taken for the ball")
    var big = SyntheticBall()
    big.camera = BallCamera(longSideFieldOfView: 63, leanBack: 8, leanSide: 2, measured: true)
    big.ball = BallFlight.V3(0.6, -1.3, 3.4)
    big.fly()
    let bigSeen = big.measured(seconds: 0.15)
    print("  full-size picture, phone leaning: speed \(fmt(bigSeen.launch?.speed ?? 0, 1)) of 62, launch \(fmt(bigSeen.launch?.launchAngle ?? 0, 1)) of 14, start \(fmt(bigSeen.launch?.startDirection ?? 0)) of 2")
    check(abs((bigSeen.launch?.speed ?? 0) / 62 - 1) < 0.04 && abs((bigSeen.launch?.launchAngle ?? 0) - 14) < 1.2
          && abs((bigSeen.launch?.startDirection ?? 0) - 2) < 0.4, "a phone tipped 8 degrees and leaning 2 is allowed for")
    // The same pictures read as if the phone stood upright: the launch angle is out by the tip.
    var upright = big
    upright.camera.leanBack = 0
    upright.camera.leanSide = 0
    let flightFit: BallFlight.Fit? = BallFlight.fit(rest: big.rest, sightings: bigSeen.path.filter { $0.t < big.impact + 0.1 }, picture: big.picture,
                                                    camera: upright.camera, faceOn: false, earliest: 0.29, latest: 0.305)
    let wrongAngle: Double = flightFit.flatMap { BallFlight.launch(from: $0, rest: big.rest, picture: big.picture, camera: upright.camera, faceOn: false, golferSide: -1)?.launchAngle } ?? 0
    print("  the same shot with the lean ignored: launch \(fmt(wrongAngle, 1))")
    check(abs(wrongAngle - 14) > 4, "which is why an imported clip, whose lean is not known, is marked rougher")

    // The same pictures read with the wrong lens: an imported clip is given an ordinary one.
    func withLens(_ shot: SyntheticBall, _ seen: [BallSighting], _ degrees: Double, faceOn: Bool) -> BallLaunch? {
        var lens: BallCamera = shot.camera
        lens.longSideFieldOfView = degrees
        let wrongPicture = BallFlight.Picture(width: Double(shot.width), height: Double(shot.height), camera: lens)
        let early: [BallSighting] = seen.filter { $0.t < shot.impact + 0.1 }
        let fitted: BallFlight.Fit? = BallFlight.fit(rest: shot.rest, sightings: early, picture: wrongPicture, camera: lens, faceOn: faceOn,
                                                     earliest: shot.impact - 0.01, latest: shot.impact + 0.01)
        return fitted.flatMap { BallFlight.launch(from: $0, rest: shot.rest, picture: wrongPicture, camera: lens, faceOn: faceOn, golferSide: -1) }
    }
    let wideLens: BallLaunch? = withLens(big, bigSeen.path, 63 * 1.1, faceOn: false)
    let narrowLens: BallLaunch? = withLens(big, bigSeen.path, 63 / 1.1, faceOn: false)
    print("  down the line read with a lens a tenth too wide: speed \(fmt(wideLens?.speed ?? 0, 1)), launch \(fmt(wideLens?.launchAngle ?? 0, 1)), start \(fmt(wideLens?.startDirection ?? 0, 2)); a tenth too narrow: \(fmt(narrowLens?.speed ?? 0, 1)), \(fmt(narrowLens?.launchAngle ?? 0, 1)), \(fmt(narrowLens?.startDirection ?? 0, 2)) (true 62, 14, 2)")
    check(wideLens != nil && narrowLens != nil, "a wrong lens still gives an answer")
    check(abs((wideLens?.speed ?? 0) / 62 - 1) < 0.25 && abs((narrowLens?.speed ?? 0) / 62 - 1) < 0.25, "and one that is rougher, not wild")

    // Too little to go on is no answer, not a guess: thirty pictures a second, or a ball
    // only a few pixels wide. (Small broadcast clips at thirty a second once read 207 mph.)
    let thirty: SyntheticBall = madeUpShot { $0.fps = 30 }
    check(thirty.measured(seconds: 0.5).launch == nil, "thirty pictures a second is too few to measure the ball")
    var tiny = SyntheticBall()
    tiny.width = 216
    tiny.height = 384
    tiny.fly()
    check(tiny.measured(seconds: 0.2).launch == nil, "a ball four pixels wide is not measured (it read \(fmt(tiny.rest.diameter, 1)) wide)")
    check(BallFinder.ballWidths(torso: 30).lowerBound >= BallFinder.leastBallWidth, "however small the golfer, a ball under six pixels is not looked for")

    // A wrong guess at when impact was, as body tracking might give.
    let lateGuess = iron.measured(seconds: 0.2, impactGuess: iron.impact + 0.03)
    let earlyGuess = iron.measured(seconds: 0.2, impactGuess: iron.impact - 0.03)
    check(abs((lateGuess.launch?.speed ?? 0) / 62 - 1) < 0.04 && abs((earlyGuess.launch?.speed ?? 0) / 62 - 1) < 0.04,
          "impact guessed three hundredths of a second out either way still measures")

    // Face-on: speed and launch angle, the same for a ball going either way.
    func faceOnShot(_ toward: Double, scan: BallScan? = nil, speed: Double = 55, launch: Double = 17) -> SyntheticBall {
        madeUpShot {
            $0.faceOn = true
            $0.ball = BallFlight.V3(0, -1.1, 3.2)
            $0.startDirection = 0
            $0.speed = speed
            $0.launchAngle = launch
            $0.towardRight = toward
            $0.scan = scan
        }
    }
    let side = faceOnShot(1).measured(seconds: 0.15)
    let otherSide = faceOnShot(-1).measured(seconds: 0.15)
    print("  face-on iron: speed \(fmt(side.launch?.speed ?? 0, 1)) of 55, launch \(fmt(side.launch?.launchAngle ?? 0, 1)) of 17 in \(side.launch?.sightings ?? 0) pictures; the other way \(fmt(otherSide.launch?.speed ?? 0, 1)), \(fmt(otherSide.launch?.launchAngle ?? 0, 1))")
    check(abs((side.launch?.speed ?? 0) / 55 - 1) < 0.03 && abs((side.launch?.launchAngle ?? 0) - 17) < 0.7, "face-on: speed within 3%, launch angle within 0.7")
    let faceWide: BallLaunch? = withLens(faceOnShot(1), side.path, 63 * 1.1, faceOn: true)
    print("  face-on read with a lens a tenth too wide: speed \(fmt(faceWide?.speed ?? 0, 1)) of 55, launch \(fmt(faceWide?.launchAngle ?? 0, 1)) of 17")
    check(abs((faceWide?.speed ?? 0) / 55 - 1) < 0.05, "face-on the lens hardly matters: the ball's own width is the ruler")
    check(abs((otherSide.launch?.speed ?? 0) - (side.launch?.speed ?? 9)) < 0.4 && abs((otherSide.launch?.launchAngle ?? 0) - (side.launch?.launchAngle ?? 9)) < 0.2,
          "face-on: a ball going the other way (a left-hander) reads the same")
    check(side.launch?.speedIsRough == true && side.launch?.startDirection == nil && side.launch?.curve == nil,
          "face-on speed is marked rough, and no direction or curve is claimed")

    // The strip-by-strip scan of a phone's picture, unknown: face-on speed reads fast for a
    // ball going one way and slow the other. Known, it is right. The launch angle is right
    // either way.
    let scan = BallScan(seconds: 0.0035, acrossX: true)
    let withScan = faceOnShot(1, scan: scan, speed: 74, launch: 11)
    let against = faceOnShot(-1, scan: scan, speed: 74, launch: 11)
    let fast: Double = withScan.measured(seconds: 0.12).launch?.speed ?? 0
    let slow: Double = against.measured(seconds: 0.12).launch?.speed ?? 0
    let known: Double = withScan.measured(seconds: 0.12, scanKnown: true).launch?.speed ?? 0
    let angleWithScan: Double = against.measured(seconds: 0.12).launch?.launchAngle ?? 0
    print("  face-on driver at 74, scan of 3.5 ms not known: \(fmt(fast, 1)) one way, \(fmt(slow, 1)) the other; known: \(fmt(known, 1)); launch \(fmt(angleWithScan, 1)) of 11")
    check(fast > 74 * 1.05 && fast < 74 * 1.2 && slow < 74 * 0.95 && slow > 74 * 0.82, "the unknown scan moves face-on speed by between a twentieth and a fifth, opposite ways for opposite hands")
    check(abs(known / 74 - 1) < 0.03, "with the scan known the speed is right")
    check(abs(angleWithScan - 11) < 0.7, "the launch angle does not depend on the scan")
    // Down the line the ball moves along the strips, not across them: the scan hardly matters.
    let scanned: SyntheticBall = madeUpShot { $0.scan = scan }
    let scannedSpeed: Double = scanned.measured(seconds: 0.2).launch?.speed ?? 0
    print("  down the line with the same unknown scan: speed \(fmt(scannedSpeed, 1)) of 62")
    check(abs(scannedSpeed / 62 - 1) < 0.04, "down the line the unknown scan costs nothing to speak of")

    // Nothing to measure: no number is better than a wrong one.
    let stays: SyntheticBall = madeUpShot { $0.impact = 10 }
    check(stays.measured(seconds: 0.2, impactGuess: 0.3).rest == nil, "a ball that is still there afterwards (a practice swing) is not a shot")
    let unseen: SyntheticBall = madeUpShot { $0.ballBrightness = 90 }
    check(unseen.measured(seconds: 0.2).launch == nil, "a ball that cannot be told from the ground gives no numbers")
    // Sightings that are not a flight: scattered at random.
    var scattered: [BallSighting] = []
    for i in 0..<12 {
        scattered.append(BallSighting(t: 0.305 + Double(i) / 240, x: 300 + iron.grain(i, 1, 2) * 60, y: 500 + iron.grain(i, 5, 9) * 80))
    }
    let nonsense: BallLaunch? = BallFlight.fit(rest: iron.rest, sightings: scattered, picture: iron.picture, camera: iron.camera,
                                               faceOn: false, earliest: 0.29, latest: 0.305)
        .flatMap { BallFlight.launch(from: $0, rest: iron.rest, picture: iron.picture, camera: iron.camera, faceOn: false, golferSide: -1) }
    check(nonsense == nil, "scattered bright spots are not a ball's flight")

    // The camera: a phone tipped so the camera looks down sees the horizon above the middle.
    let down = BallCamera(longSideFieldOfView: 63, leanBack: 10, leanSide: 0, measured: true)
    let downPicture = BallFlight.Picture(width: 1080, height: 1920, camera: down)
    let horizon: Double = downPicture.pixel(BallFlight.Level(camera: down).toCamera(BallFlight.V3(0, 0, 1)))?.y ?? 9999
    check(horizon < 960 - 200 && horizon > 960 - 320, "a phone tipped 10 degrees down has the horizon about 260 pixels above the middle (\(fmt(horizon, 0)))")
    check(BallCamera(longSideFieldOfView: 63, leanBack: 0, leanSide: 90).up == BallFlight.V3(0, 1, 0), "a phone on its side is treated as upright, not as leaning 90 degrees")
    check(abs(downPicture.focal - 1566) < 3, "a 63 degree lens is 1566 pixels long in a 1920 picture (\(fmt(downPicture.focal, 0)))")

    // Words: estimates, no side named, and what is rough or assumed is said.
    var worded = BallLaunch()
    worded.speed = 57.2
    worded.launchAngle = 16.4
    worded.startDirection = -2.6
    worded.cameraMeasured = true
    let lines = BallFlight.lines(worded)
    let all: String = (lines.map { $0.title + " " + $0.value + " " + ($0.note ?? "") }.joined(separator: " ") + " " + BallFlight.caution(worded)).lowercased()
    check(lines.first { $0.title == "Ball speed" }?.value == "about 128 mph", "57.2 m/s is shown as about 128 mph")
    check(lines.first { $0.title == "Launch angle" }?.value == "about 16°", "launch angle is 'about'")
    check(lines.first { $0.title == "Start direction" }?.value == "about 3° to your side", "a ball starting on the golfer's side is worded so")
    worded.startDirection = 4.2
    check(BallFlight.lines(worded).first { $0.title == "Start direction" }?.value == "about 4° to the far side", "and one starting the other side 'the far side'")
    worded.startDirection = 0.3
    check(BallFlight.lines(worded).first { $0.title == "Start direction" }?.value == "along the camera's line", "under a degree is 'along the camera's line'")
    check(!all.contains(" left") && !all.contains(" right") && !all.contains("target"), "no side is named and no target is claimed")
    check(all.contains("never checked against a launch monitor") && all.contains("where the camera points"), "the numbers are called estimates, against the camera's aim")
    worded.speedIsRough = true
    worded.cameraMeasured = false
    let rough = BallFlight.lines(worded).first { $0.title == "Ball speed" }
    check(rough?.value == "roughly 130 mph" && (rough?.note ?? "").contains("strip by strip"), "a rough speed is rounded to five and says why")
    check(BallFlight.caution(worded).contains("assumed"), "a clip not filmed in range mode says the camera is assumed")

    // What is saved: an older ball path reads as a path with no launch, and the new form
    // still reads as a path.
    let older: Data = Data(#"{"points":[{"t":1,"x":0.5,"y":0.7},{"t":1.1,"x":0.5,"y":0.6}]}"#.utf8)
    let asNew: BallMeasured? = try? JSONDecoder().decode(BallMeasured.self, from: older)
    check(asNew?.points.count == 2 && asNew?.launch == nil, "a ball path saved before reads as one without a launch")
    let saved: Data = (try? JSONEncoder().encode(BallMeasured(points: [BallPoint(t: 1, x: 0.5, y: 0.7)], launch: worded))) ?? Data()
    let asPath: BallTrack? = try? JSONDecoder().decode(BallTrack.self, from: saved)
    let back: BallMeasured? = try? JSONDecoder().decode(BallMeasured.self, from: saved)
    check(asPath?.points.count == 1 && back?.launch == worded, "a measured ball is saved with its launch and still draws as a path")
}

print("\n== Course mode: yards, bends, hazards and wind worked out on the phone ==")
do {
    let course = CourseDemo.round
    let one = course.holes[0], two = course.holes[1], three = course.holes[2]
    func near(_ a: Int?, _ b: Int, _ slack: Int = 1) -> Bool { a.map { abs($0 - b) <= slack } ?? false }

    // Distance and direction over the ground.
    let origin = CourseDemo.spot(east: 0, north: 0)
    check(abs(Geo.yards(origin, CourseDemo.spot(east: 300, north: 400)) - 500) < 0.5, "300 east and 400 north is 500 yards away")
    check(abs(Geo.bearing(from: origin, to: CourseDemo.spot(east: 100, north: 0)) - 90) < 0.5, "due east is 90 degrees")
    check(abs(Geo.bearing(from: origin, to: CourseDemo.spot(east: -100, north: -100)) - 225) < 0.5, "south-west is 225 degrees")
    let degreeNorth = Geo.yards(GeoPoint(latitude: 43, longitude: -79), GeoPoint(latitude: 44, longitude: -79))
    check(abs(degreeNorth - 121_600) < 300, "a degree of latitude is about 121,600 yards (\(fmt(degreeNorth, 0)))")

    // From 150 yards up the first fairway.
    let here = CourseDemo.position
    let r = CourseMaths.reading(from: here, on: one)
    print("hole 1 from the fairway: middle \(r.toCenter ?? -1), front \(r.toFront ?? -1), back \(r.toBack ?? -1), \(r.cornerLine ?? "no bend"), off line \(r.offLine)")
    for h in r.hazards { print("  " + h.line) }
    check(near(r.toCenter, 234), "middle of the green is 234 yards away")
    check((r.toFront ?? 0) < (r.toCenter ?? 0) && (r.toCenter ?? 0) < (r.toBack ?? 0), "front is nearer than the middle, back further")
    check(near(r.toCorner, 100) && r.bendsLeft, "the hole bends left 100 yards ahead")
    check(r.cornerLine == "Bends left in \(r.toCorner ?? 0) yards", "and the card says so")
    check(near(r.offLine, 4), "the golfer is 4 yards off the line")
    check(r.hazards.count == 2, "both hazards are ahead")
    if r.hazards.count == 2 {
        check(r.hazards[0].kind == .bunker && r.hazards[0].side == .left, "the bunker is nearer, and left")
        check(near(r.hazards[0].reach, 75) && near(r.hazards[0].carry, 95), "75 to reach it, 95 to carry it")
        check(r.hazards[1].kind == .water && r.hazards[1].side == .right, "the water is right of the line into the green")
        check(r.hazards[0].line.hasPrefix("Bunker, left: ") && r.hazards[0].line.contains("to reach") && r.hazards[0].line.contains("to carry"), "a hazard reads 'Bunker, left: N to reach, N to carry'")
    }
    check(abs((r.shotBearing ?? -1) - 357.7) < 1.5, "the next shot is toward the bend, just west of north")

    // Past the bend there is no bend ahead, the bunker is behind, and the shot is at the green.
    let past = CourseMaths.reading(from: CourseDemo.spot(east: -20, north: 275), on: one)
    check(past.toCorner == nil && past.cornerLine == nil, "past the bend, no bend is announced")
    check(past.hazards.count == 1 && past.hazards.first?.kind == .water, "a bunker already passed is not listed")
    check(abs((past.shotBearing ?? -1) - 313.3) < 2, "the shot is now at the green, north-west")

    // A straight hole, a hazard on the line, a bend the other way.
    let fromTee = CourseMaths.readingFromTee(of: two)
    check(near(fromTee?.toCenter, 150) && fromTee?.toCorner == nil, "a straight par 3 is 150 from its tee with no bend")
    check(fromTee?.toFront == nil && fromTee?.toBack == nil, "front and back are left out when the green's edges are not mapped")
    check(fromTee?.hazards.first?.side == .middle && (fromTee?.hazards.first?.line.contains("in the line of play") ?? false), "a bunker on the line is 'in the line of play'")
    let threeTee = CourseMaths.readingFromTee(of: three)
    check(threeTee?.bendsLeft == false && near(threeTee?.toCorner, 280), "the third bends right 280 yards from its tee")
    check(threeTee?.hazards.isEmpty == true, "a hole with nothing mapped lists nothing")
    var kinked = two
    kinked.line = [CourseDemo.spot(east: -150, north: 420), CourseDemo.spot(east: -10, north: 420), CourseDemo.spot(east: 0, north: 426)]
    check(CourseMaths.readingFromTee(of: kinked)?.toCorner == nil, "a kink beside the green is not called a bend")
    var bare = two
    bare.line = []
    check(near(CourseMaths.readingFromTee(of: bare)?.toCenter, 150), "a hole with no mapped line is measured tee straight to green")

    // Which hole the golfer is on.
    check(CourseMaths.holeNumber(at: here, in: course.holes, current: nil) == 1, "150 yards up the first is hole 1")
    check(CourseMaths.holeNumber(at: CourseDemo.spot(east: -150, north: 421), in: course.holes, current: 1) == 2, "on the second tee the card moves to hole 2")
    // Beside the first green, some 25 yards nearer the second hole's line: still on the first.
    let between = CourseDemo.spot(east: -100, north: 400)
    let off1 = CourseMaths.distance(from: between, toLineOf: one) ?? 0, off2 = CourseMaths.distance(from: between, toLineOf: two) ?? 0
    check(off2 < off1 && off1 - off2 < CourseMaths.switchMargin, "a spot a little nearer the next hole (\(fmt(off1, 0)) against \(fmt(off2, 0)) yards)")
    check(CourseMaths.holeNumber(at: between, in: course.holes, current: 1) == 1, "keeps the golfer on the hole they were playing")
    check(CourseMaths.holeNumber(at: between, in: course.holes, current: nil) == 2, "and with no hole yet, takes the nearer")
    check(CourseMaths.holeNumber(at: CourseDemo.spot(east: 2000, north: 2000), in: course.holes, current: 1) == nil, "a mile away is on no hole")

    // Wind against the shot. A shot due north (0 degrees):
    func w(_ speed: Double, from: Double, gust: Double? = nil) -> WindOnShot {
        CourseMaths.wind(CourseWind(speedMph: speed, gustMph: gust, fromDegrees: from, asOf: nil), onShotToward: 0)
    }
    check(w(12, from: 0).line == "12 mph into" && abs(w(12, from: 0).against - 12) < 0.01, "wind from dead ahead is 'into'")
    check(w(12, from: 180).line == "12 mph helping", "wind from behind is 'helping'")
    check(w(12, from: 90).line == "12 mph across, from the right", "wind from the east on a shot north comes from the right")
    check(w(12, from: 270).line == "12 mph across, from the left", "and from the west, from the left")
    check(w(12, from: 315).line == "12 mph into, from the left", "a quartering wind names both")
    check(w(12, from: 135).line == "12 mph helping, from the right", "behind and to one side names both")
    check(w(2, from: 90).line == "Calm", "under 3 mph is calm")
    check(w(12, from: 0, gust: 20).line == "12 mph into, gusts 20" && w(12, from: 0, gust: 14).line == "12 mph into", "gusts are said when well above the wind")
    check(CourseMaths.wind(CourseWind(speedMph: 10, gustMph: nil, fromDegrees: 90, asOf: nil), onShotToward: 90).line == "10 mph into", "the same wind is 'into' for a shot that faces it")

    // What is said about the phone's own position, and the golfer's game.
    check(CourseMaths.gpsNote(accuracyYards: 6) == nil, "a good position needs no remark")
    check((CourseMaths.gpsNote(accuracyYards: 22) ?? "").contains("about 22 yards"), "a middling one says how good")
    check((CourseMaths.gpsNote(accuracyYards: 80) ?? "").contains("rough"), "a poor one says the yardages are rough")
    check((CourseMaths.gpsNote(accuracyYards: nil) ?? "").contains("Waiting"), "none yet says it is waiting")
    let game = CourseMaths.gameLines(choice: .miss(.slice), lastSession: "Hips toward the ball in 6 of 10 swings")
    check(game.count == 2 && game[0].contains("slice") && game[1].hasPrefix("Your last range session: "), "the miss being worked on and the last session are shown")
    check(CourseMaths.gameLines(choice: .area(.auto), lastSession: nil).isEmpty, "with neither, nothing is shown")
    let everything = (r.hazards.map { $0.line } + [r.cornerLine ?? ""] + game + [w(12, from: 315).line]).joined(separator: " ").lowercased()
    for banned in ["should", "hit a", "club up", "club down", "plays like", "aim "] {
        check(!everything.contains(banned), "the card gives no advice ('\(banned)')")
    }
    check(CourseMaths.costLine(spentMicros: 21_000, balanceMicros: 950_000) == "This round has used about 2.1 cents of your GolfKit balance (95.0 cents left).", "the cost is said in cents")

    // What can be asked of GolfKit: never where the golfer is.
    let tee = CourseTee(name: "White", gender: "M")
    let asks: [CourseAsk] = [.search("Made-up Links"), .course("77"), .tees(course: "77"), .holes(course: "77", tee: tee),
                             .hole(3, course: "77", tee: tee), .bunkers(hole: 3, course: "77"), .water(hole: 3, course: "77"), .wind(course: "77")]
    check(Set(asks.map { $0.tool }) == ["search_courses", "get_course", "list_tees", "list_holes", "get_hole", "get_bunkers", "get_water", "get_wind"],
          "the app asks eight kinds of question and no other")
    for ask in asks {
        check(Set(ask.fields.keys).isSubset(of: CourseAsk.allowedFields), "\(ask.tool) carries only allowed fields")
        let sent = (String(data: ask.body, encoding: .utf8) ?? "").lowercased()
        check(!sent.contains("lat") && !sent.contains("lon") && !sent.contains("position"), "\(ask.tool) carries no position")
    }
    check(!CourseAsk.allowedFields.contains("latitude") && !CourseAsk.allowedFields.contains("longitude"), "no question has a field for a position")
    let holeBody = String(data: CourseAsk.hole(3, course: "77", tee: tee).body, encoding: .utf8) ?? ""
    check(holeBody.contains("\"hole\":3") && holeBody.contains("\"courseId\":\"77\"") && holeBody.contains("\"gender\":\"M\""), "a hole is asked for by number, course and tee (\(holeBody))")

    // Reading GolfKit's answers (made-up numbers in GolfKit's shapes).
    func read<T: Decodable & Sendable>(_ type: T.Type, _ json: String, status: Int = 200) -> Result<GolfKitReply.Answer<T>, GolfKitReply.Problem> {
        GolfKitReply.read(type, from: Data(json.utf8), status: status)
    }
    let searchJSON = #"{"data":{"terms":{"version":"1","rule":"x"},"results":[{"id":"12","name":"Made-up Links","city":"Nowhere","state":"CA-ON","country":"CA","access":"Public","holeGeometryAvailable":true},{"id":34,"name":"Other","holeGeometryAvailable":false}]},"usage":{"tool":"search_courses","costMicros":1000,"balanceMicros":998000}}"#
    if case .success(let found) = read(GolfKitReply.Search.self, searchJSON) {
        let results = found.payload.results ?? []
        check(results.count == 2 && results[0].id == "12" && results[1].id == "34", "a search is read, ids as text or as numbers")
        check(results.first?.detail == "Nowhere, ON, CA · Public", "a course's place and access read on one line (\(results.first?.detail ?? ""))")
        check(found.costMicros == 1000 && found.balanceMicros == 998_000, "the cost and the balance are read")
    } else { check(false, "a search answer is read") }
    let holeJSON = #"{"data":{"courseId":"12","hole":3,"par":5,"teeSet":{"name":"White","gender":"M"},"yards":522,"measuredYards":554,"tee":{"latitude":10.0,"longitude":-30.0},"green":{"front":null,"center":{"latitude":10.004,"longitude":-30.001},"back":null,"depthYards":null},"centerline":[{"latitude":10.0,"longitude":-30.0},{"latitude":10.002,"longitude":-30.0},{"latitude":10.004,"longitude":-30.001}]},"usage":{"costMicros":1000}}"#
    if case .success(let got) = read(GolfKitReply.Hole.self, holeJSON) {
        let hole = got.payload.made(number: 3)
        check(hole.par == 5 && hole.cardYards == 522 && hole.line.count == 3 && hole.greenCenter != nil && hole.greenFront == nil, "a hole is read: par, card yards, line, and a green with only its middle")
    } else { check(false, "a hole answer is read") }
    let hazardJSON = #"{"data":{"courseId":"12","hole":3,"features":{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"kind":"bunker","penalty":null},"geometry":{"type":"Polygon","coordinates":[[[-30.0,10.001],[-30.0001,10.001],[-30.0001,10.0011],[-30.0,10.001]]]}},{"type":"Feature","properties":{"kind":"water","penalty":"red"},"geometry":{"type":"MultiPolygon","coordinates":[[[[-30.0,10.002],[-30.0001,10.002],[-30.0001,10.0021],[-30.0,10.002]]],[[[-30.0,10.003],[-30.0001,10.003],[-30.0001,10.0031],[-30.0,10.003]]]]}},{"type":"Feature","properties":{},"geometry":null}]},"count":3},"usage":{"costMicros":1000}}"#
    if case .success(let got) = read(GolfKitReply.Hazards.self, hazardJSON) {
        let hazards = got.payload.made(fallback: .bunker)
        check(hazards.count == 3 && hazards[0].kind == .bunker && hazards[1].kind == .water && hazards[2].kind == .water, "hazards are read: one outline, and two under one name")
        check(abs((hazards.first?.outline.first?.latitude ?? 0) - 10.001) < 1e-9 && abs((hazards.first?.outline.first?.longitude ?? 0) + 30) < 1e-9, "an outline's pairs are read east first, then north")
    } else { check(false, "a hazard answer is read") }
    let emptyJSON = #"{"data":{"courseId":"12","hole":3,"features":{"type":"FeatureCollection","features":[]},"count":0,"charged":false},"usage":{"costMicros":0,"balanceMicros":5}}"#
    if case .success(let got) = read(GolfKitReply.Hazards.self, emptyJSON) {
        check(got.payload.made(fallback: .water).isEmpty && got.costMicros == 0, "a hole with nothing mapped reads as no hazards, at no cost")
    } else { check(false, "an empty hazard answer is read") }
    let windJSON = #"{"data":{"terms":{"version":"1","weather":{"text":"Weather data by Open-Meteo.com","url":"x"},"odbl":"Map data from OpenStreetMap"},"courseId":"12","current":{"time":"2026-01-01T15:30:00.000Z","localTime":"2026-01-01T10:30-05:00","speedMph":18.7,"gustMph":43.4,"directionFromDeg":222,"directionFrom":"SW"},"hourly":[]},"usage":{"costMicros":1000}}"#
    if case .success(let got) = read(GolfKitReply.Wind.self, windJSON) {
        let wind = got.payload.made
        check(wind?.speedMph == 18.7 && wind?.gustMph == 43.4 && wind?.fromDegrees == 222 && wind?.asOf == "10:30", "the wind is read with the course's own clock time")
        check(GolfKitReply.credits(got.payload.terms) == ["Map data from OpenStreetMap", "Weather data by Open-Meteo.com"], "credits the terms ask for are read, as a sentence or as an object")
    } else { check(false, "a wind answer is read") }
    let listJSON = #"{"data":{"courseId":"12","holes":[{"number":2,"par":4},{"number":1,"par":4},{"number":2}]},"usage":{"costMicros":1000}}"#
    if case .success(let got) = read(GolfKitReply.HoleList.self, listJSON) {
        check(got.payload.numbers == [1, 2], "the list of holes is read in order, each once")
    } else { check(false, "a list of holes is read") }
    let teesJSON = #"{"data":{"courseId":"12","tees":[{"name":"Blue","gender":"M"},{"name":"Red","gender":"F"},{"name":"Gold"}]},"usage":{"costMicros":1000}}"#
    if case .success(let got) = read(GolfKitReply.Tees.self, teesJSON) {
        let tees = got.payload.tees ?? []
        check(tees.map { $0.title } == ["Blue (men's card)", "Red (women's card)", "Gold"], "tee sets are read and told apart")
    } else { check(false, "a tee answer is read") }
    let refusedJSON = #"{"error":{"code":"unauthorized","message":"Send your key","charged":false,"terms":{"version":"1"}}}"#
    if case .failure(let problem) = read(GolfKitReply.Search.self, refusedJSON, status: 401) {
        check(problem == .refused(code: "unauthorized", status: 401) && problem.message.contains("key"), "a refused key is said to be the key")
    } else { check(false, "a refusal is read as one") }
    if case .failure(let problem) = read(GolfKitReply.Search.self, "<html>busy</html>", status: 502) {
        check(problem == .unreadable(status: 502), "an answer that is not GolfKit's is unreadable, not a crash")
    } else { check(false, "nonsense is not read as an answer") }
    check(GolfKitReply.Problem.noAnswer.message.contains("signal"), "no answer points at the signal")
    check(course.totalPar == 12 && course.totalYards == 1060, "a round's par and length are the holes' added up")

    // Keeping a course on the phone: only as each answer's own notice allows.
    func terms(_ licence: String) -> GolfKitReply.Terms? {
        let json = "{\"data\":{\"terms\":{\"version\":\"1\"" + licence + "}},\"usage\":{}}"
        if case .success(let got) = read(GolfKitReply.Hazards.self, json) { return got.payload.terms }
        return nil
    }
    let notRecorded = terms(#","licence":{"inForce":true,"appId":null,"retain":{"allowed":false,"fields":[],"courseShapes":false,"reason":"not_recorded"}}"#)
    let shapes = terms(#","licence":{"retain":{"allowed":true,"fields":[],"courseShapes":true}}"#)
    let cardOnly = terms(#","licence":{"retain":{"allowed":true,"fields":["par","yards"],"courseShapes":false}}"#)
    let byField = terms(#","licence":{"retain":{"allowed":true,"fields":["par","yards","centerline","green","features"],"courseShapes":false}}"#)
    check(notRecorded?.licence?.retain?.allowed == false, "the notice on an answer is read")
    check(!CourseKeeping.mayKeepHole(nil) && !CourseKeeping.mayKeepHole(terms("")), "an answer with no notice is not kept")
    check(!CourseKeeping.mayKeepHole(notRecorded), "nor one whose notice says no")
    check(CourseKeeping.mayKeepHole(shapes) && CourseKeeping.mayKeepHazards(shapes, count: 2), "one that allows the course's shapes is kept")
    check(!CourseKeeping.mayKeepHole(cardOnly) && !CourseKeeping.mayKeepHazards(cardOnly, count: 2), "one that allows the card alone does not let the hole's map be kept")
    check(CourseKeeping.mayKeepHole(byField) && CourseKeeping.mayKeepHazards(byField, count: 1), "one that names the map's fields does")
    check(CourseKeeping.mayKeepHazards(nil, count: 0), "a hole with no hazards mapped has nothing to keep, so nothing stops it")
    let day = 86_400.0, then = Date(timeIntervalSince1970: 1_800_000_000)
    let held = SavedCourse(round: course, savedAt: then, forGood: false)
    let kept = SavedCourse(round: course, savedAt: then, forGood: true, played: [then])
    check(held.use(now: then.addingTimeInterval(5 * 3600)) == .use, "a course held for the round is used again five hours on")
    check(held.use(now: then.addingTimeInterval(25 * 3600)) == .discard, "and thrown away after a day")
    check(held.use(now: then.addingTimeInterval(-2 * day)) == .discard, "or if the phone's clock has gone backwards")
    check(kept.use(now: then.addingTimeInterval(200 * day)) == .use, "a course kept for good is used months later")
    check(kept.use(now: then.addingTimeInterval(366 * day)) == .fetchAgain, "and fetched afresh after a year")
    let stored = (try? JSONEncoder().encode(kept)) ?? Data()
    let back = try? JSONDecoder().decode(SavedCourse.self, from: stored)
    check(back == kept && back?.round.holes[0].hazards.count == 2, "a kept course reads back as it was written")
    // A course of the golfer's own: typed from the club's card, greens marked by standing on them.
    var mine = OwnCourse.make(id: "abc", name: "  Home  ", tee: "", pars: [4, 9, 3], yards: [380, nil, 0])
    check(OwnCourse.isOwn(mine.courseId) && !OwnCourse.isOwn(course.courseId), "a course of the golfer's own is told from a fetched one")
    check(mine.name == "Home" && mine.tee.name == "My tees" && mine.holes.map { $0.par ?? 0 } == [4, 6, 3], "what was typed is tidied: a name trimmed, an empty tee named, a par kept to 3 to 6")
    check(mine.holes.map { $0.cardYards ?? -1 } == [380, -1, -1] && mine.totalYards == nil && mine.totalPar == 13, "missing yards stay missing, and the total is left out")
    let stand = CourseDemo.spot(east: 0, north: 0)
    check(CourseMaths.readingFromTee(of: mine.holes[0]) == nil && CourseMaths.reading(from: stand, on: mine.holes[0]).toCenter == nil, "before a green is marked there is no yardage to show")
    check(!CourseMaths.isAt(stand, mine), "and the golfer is not yet known to be at the course")
    mine = OwnCourse.marking(green: CourseDemo.spot(east: 0, north: 160), hole: 1, in: mine)
    let toMine = CourseMaths.reading(from: stand, on: mine.holes[0])
    check(near(toMine.toCenter, 160) && abs((toMine.shotBearing ?? -1) - 0) < 0.5 && toMine.hazards.isEmpty && toMine.toCorner == nil, "once marked, the green is 160 yards due north, with nothing else claimed")
    check(CourseMaths.isAt(stand, mine) && !CourseMaths.isAt(CourseDemo.spot(east: 3000, north: 0), mine), "the golfer is at the course near a marked green, not two miles off")
    check(OwnCourse.greensMarked(mine) == 1 && CourseMaths.holeNumber(at: stand, in: mine.holes, current: nil) == nil, "a hole with only its green marked has no line to follow")
    mine = OwnCourse.marking(tee: stand, hole: 1, in: mine)
    check(CourseMaths.holeNumber(at: CourseDemo.spot(east: 5, north: 80), in: mine.holes, current: nil) == 1 && near(CourseMaths.readingFromTee(of: mine.holes[0])?.toCenter, 160), "with its tee marked too, the card can follow the golfer on to it")
    check(CourseMaths.isAt(here, course), "a fetched course knows the golfer is on it from its lines")
    let ownKept = SavedCourse(round: mine, savedAt: then, forGood: true, own: true)
    check(ownKept.use(now: then.addingTimeInterval(2000 * day)) == .use, "a course of the golfer's own is never fetched again or thrown away")
    let older = Data(#"{"round":{"courseId":"x","name":"n","tee":{"name":"t"},"holes":[]},"savedAt":0,"forGood":true,"played":[]}"#.utf8)
    check((try? JSONDecoder().decode(SavedCourse.self, from: older))?.own == nil, "a course saved before own courses existed still reads")

    check(kept.fileName == "demo-White-M.json" && CourseKeeping.fileName(course: "../x", tee: CourseTee(name: "Red/Yellow", gender: nil)) == "---x-Red-Yellow-.json", "its file is named from the id and tee, letters and digits only")
}

print(failures == 0 ? "\nALL CHECKS PASSED" : "\n\(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
