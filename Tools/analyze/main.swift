import Foundation
import AVFoundation
import CoreGraphics
import ImageIO

// Runs SwingLab's real analysis on a real video, on a Mac in the cloud.
// usage: analyze <video file> <output folder>
// Name a file with "faceon" or "face-on" in it to analyze it as a face-on clip.
//
// Writes: summary.txt, metrics.json, annotated key-position frames (skeleton, hand path,
// club guess), a strip of club-tracking frames, and clean frames for labelling the clubhead.

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: analyze <video file> <output folder>")
    exit(2)
}
let videoURL = URL(fileURLWithPath: arguments[1])
let outURL = URL(fileURLWithPath: arguments[2])
try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

var lines: [String] = []
func say(_ s: String) {
    print(s)
    lines.append(s)
}
func fmt(_ v: Double?, _ digits: Int = 1) -> String {
    guard let v else { return "–" }
    return String(format: "%.\(digits)f", v)
}
func finish() -> Never {
    try? lines.joined(separator: "\n").write(to: outURL.appendingPathComponent("summary.txt"), atomically: true, encoding: .utf8)
    exit(0)
}

let lowerName = videoURL.lastPathComponent.lowercased()
let faceOn = lowerName.contains("faceon") || lowerName.contains("face-on") || lowerName.contains("face_on")
let started = Date()

say("VIDEO \(videoURL.lastPathComponent)  (\(faceOn ? "face-on" : "down the line"))")
let asset = AVURLAsset(url: videoURL)
guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first else {
    say("Could not open this file as a video.")
    finish()
}
let duration = (try? await asset.load(.duration).seconds) ?? 0
let frameRate = (try? await videoTrack.load(.nominalFrameRate)) ?? 0
let naturalSize = (try? await videoTrack.load(.naturalSize)) ?? .zero
say(String(format: "Length %.2f s, %.0f fps, %.0f × %.0f", duration, Double(frameRate), naturalSize.width, naturalSize.height))

// 1. Body tracking
let poseStart = Date()
let pose: PoseTrack
do {
    pose = try await PoseExtractor.extract(url: videoURL, targetFPS: 120) { _ in }
} catch {
    say("Body tracking failed: \(error.localizedDescription)")
    finish()
}
let expected = max(1, Int(duration * min(120, Double(max(frameRate, 1)))))
say(String(format: "Body tracking: found a person in %d sampled frames (about %d expected), %.1f s to run",
           pose.frames.count, expected, Date().timeIntervalSince(poseStart)))
if let first = pose.frames.first {
    let seen = Joint.allCases.filter { first.point($0) != nil }.map { $0.rawValue }
    say("Joints seen in the first frame: \(seen.joined(separator: ", "))")
}
var wristFrames = 0
for frame in pose.frames where frame.point(.leftWrist) != nil || frame.point(.rightWrist) != nil { wristFrames += 1 }
say("Wrists visible in \(wristFrames) of \(pose.frames.count) frames")

// 2. Swing analysis
var metrics = SwingAnalyzer(track: pose, leftHanded: false, faceOn: faceOn).analyze()

// The strike, by sound, exactly as the app listens for it when it saves a clip: a click near
// impact times impact more finely than the pictures can and says a ball was hit.
var strike: [String: Any] = [:]
var strikeLine = "Strike sound: no swing to listen around"
var soundTime: Double?
var ballStruck: Bool?
if let impact = metrics.impactTime {
    strike["pictureImpact"] = impact
    switch await ImpactSound.find(url: videoURL, near: impact) {
    case .hit(let hit):
        soundTime = hit.time
        ballStruck = true
        metrics = SwingAnalyzer(track: pose, leftHanded: false, faceOn: faceOn, impactSoundTime: soundTime).analyze()
        strike["heard"] = true
        strike["time"] = hit.time
        strike["strength"] = hit.strength
        strike["used"] = metrics.impactSoundTime != nil
        strikeLine = String(format: "Strike sound: heard at %.3f s, %.0f dB above the background (impact by the pictures alone: %.3f s; used: %@)",
                            hit.time, hit.strength, impact, metrics.impactSoundTime != nil ? "yes" : "no, too far from the pictures")
    case .noStrike:
        ballStruck = false
        strike["heard"] = false
        strikeLine = "Strike sound: not heard (the clip has sound, with no click near impact)"
    case .noAudio:
        strikeLine = "Strike sound: the clip has no sound"
    }
}

// 3. Club tracking (down the line only)
var club: ClubTrack?
if !faceOn, metrics.impactTime != nil {
    let clubStart = Date()
    club = try? await ClubTracker.track(url: videoURL, pose: pose, metrics: metrics)
    if let club {
        metrics = SwingAnalyzer(track: pose, leftHanded: false, faceOn: faceOn, club: club, impactSoundTime: soundTime).analyze()
        say(String(format: "Club tracking: %d frames, club found in %@%% of swing frames, %.1f s to run",
                   club.frames.count, fmt(metrics.clubTrackQuality.map { $0 * 100 }, 0), Date().timeIntervalSince(clubStart)))
    } else {
        say("Club tracking: produced nothing for this clip")
    }
}
// 3b. The ball's launch (experimental), as the app measures it when it saves a clip: not for
// a swing with no strike heard. The lens and the phone's lean are not known for a clip that
// range mode did not film, so a typical phone's are assumed.
var ballLines: [String] = []
if let impact = metrics.impactTime, ballStruck != false, !metrics.pictureMoved {
    let ballStart = Date()
    if let outcome = try? await BallMeasure.measure(url: videoURL, impactTime: impact, pose: pose, faceOn: faceOn, camera: .assumed) {
        ballLines.append(String(format: "Ball: %@, %.1f s to run", outcome.note, Date().timeIntervalSince(ballStart)))
        if let found = outcome.measured, let launch = found.launch {
            for line in BallFlight.lines(launch) { ballLines.append("  \(line.title): \(line.value)") }
            ballLines.append(String(format: "  (speed %.1f m/s, launch %.1f°, start %@°, impact at %.3f s)", launch.speed ?? 0, launch.launchAngle ?? 0,
                                    launch.startDirection.map { String(format: "%+.1f", $0) } ?? "-", launch.impactTime))
            ballLines.append("  " + BallFlight.caution(launch))
            if let data = try? JSONEncoder().encode(found) { try? data.write(to: outURL.appendingPathComponent("ball.json")) }
        }
    } else {
        ballLines.append("Ball: the clip could not be read")
    }
} else {
    ballLines.append("Ball: not looked for (no swing, no strike heard, or the picture moved)")
}

// As the app saves it: the strike is kept through club tracking, which measures the swing again.
metrics.ballStruck = ballStruck
if soundTime != nil { strike["used"] = metrics.impactSoundTime != nil }
if let data = try? JSONSerialization.data(withJSONObject: strike, options: [.prettyPrinted, .sortedKeys]) {
    try? data.write(to: outURL.appendingPathComponent("strike.json"))
}

say("")
say("SWING")
if let a = metrics.addressTime, let t = metrics.topTime, let i = metrics.impactTime {
    say(String(format: "Takeaway %.2f s, top %.2f s, impact %.2f s", a, t, i))
    say("Tempo \(fmt(metrics.tempoRatio, 2)) : 1   backswing \(fmt(metrics.backswingDuration, 2)) s, downswing \(fmt(metrics.downswingDuration, 2)) s")
    if let note = metrics.tempoDescription { say(note) }
    say("Detected as \(metrics.detectedLeftHanded == true ? "left" : "right")-handed")
} else {
    say("No full swing found.")
}
say(strikeLine)
for line in ballLines { say(line) }
say("")
say("FEEDBACK")
for finding in metrics.findings {
    say("[\(finding.severity.rawValue)] \(finding.title) — \(finding.detail)")
}
say("")
say("NUMBERS")
let numbers: [(String, Double?)] = [
    ("Spine at address (deg)", metrics.spineAngleAddress), ("Spine at top (deg)", metrics.spineAngleTop),
    ("Spine at impact (deg)", metrics.spineAngleImpact), ("Posture change (deg)", metrics.postureChange),
    ("Hips toward ball (% torso)", metrics.hipDriftPct), ("Hip lift at impact (% torso)", metrics.hipLiftPct),
    ("Head move to top (% torso)", metrics.headMoveTopPct), ("Head move to impact (% torso)", metrics.headMoveImpactPct),
    ("Trail knee flex (deg)", metrics.trailKneeFlexAddress), ("Downswing hand path shift (% torso)", metrics.handPathShiftPct),
    ("Club steepening (deg)", metrics.shaftSteepeningDeg),
    ("Sway (% torso)", metrics.swayPct), ("Hip shift at impact (% torso)", metrics.hipShiftImpactPct),
    ("Side tilt at impact (deg)", metrics.sideTiltImpact), ("Lead arm at top (deg)", metrics.leadArmAngleTop),
    ("Stance / shoulder width", metrics.stanceWidthRatio)
]
for (name, value) in numbers where value != nil {
    say("\(name): \(fmt(value))")
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
if let data = try? encoder.encode(metrics) {
    try? data.write(to: outURL.appendingPathComponent("metrics.json"))
}
// The tracking itself, kept beside the results (which stay private), so a change to the analysis
// can be tried on this clip again without a Mac.
if let data = try? JSONEncoder().encode(pose) {
    try? data.write(to: outURL.appendingPathComponent("pose.json"))
}
if let club, let data = try? JSONEncoder().encode(club) {
    try? data.write(to: outURL.appendingPathComponent("club.json"))
}

// The swing line, marks and plane line exactly as the app's swing screen makes them.
let trace = SwingTrace.make(track: pose, metrics: metrics, faceOn: faceOn, club: club)
if let trace {
    say("")
    say("SWING LINE: follows the \(trace.source.name.lowercased()); \(trace.back.count) points back, \(trace.down.count) down, \(trace.through.count) through")
    if let plane = trace.plane {
        say("Plane line: ball taken from \(plane.ball.source.rawValue)")
    }
}

// 4. 3D model (Apple's 3D pose): this is the first time it runs on real footage.
if let a = metrics.addressTime, let t = metrics.topTime, let i = metrics.impactTime {
    let start3D = Date()
    let times = Pose3DExtractor.sampleTimes(address: a, top: t, impact: i)
    if let track3D = try? await Pose3DExtractor.extract(url: videoURL, times: times, progress: { _ in }), !track3D.frames.isEmpty {
        say("")
        say(String(format: "3D MODEL: %d of %d frames, %.1f s to run", track3D.frames.count, times.count, Date().timeIntervalSince(start3D)))
        let topIndex = track3D.index(nearest: t)
        let impactIndex = track3D.index(nearest: i)
        let sign = Kinematics.turnSign(track3D, topIndex: topIndex)
        func describe(_ label: String, _ index: Int?) {
            guard let index else { return }
            let angles = Kinematics.angles(track3D, at: index, sign: sign)
            say("\(label): pelvis turn \(fmt(angles.pelvisTurn, 0))°, chest turn \(fmt(angles.chestTurn, 0))°, difference \(fmt(angles.xFactor, 0))°, forward bend \(fmt(angles.chestBend, 0))°, side bend \(fmt(angles.sideBend, 0))°")
        }
        describe("Address", 0)
        describe("Top", topIndex)
        describe("Impact", impactIndex)
        if let sequence = Kinematics.sequence(track3D, topTime: t, impactTime: i) {
            say(String(format: "Kinematic sequence: %@ (pelvis %.0f°/s, chest %.0f°/s, hands %.1f m/s)",
                       sequence.order.joined(separator: " > "), sequence.pelvisPeak, sequence.chestPeak, sequence.handsPeak))
        } else {
            say("Kinematic sequence: not enough 3D frames in the downswing")
        }
        if let first = track3D.frames.first {
            let raw = first.joints.sorted { $0.key < $1.key }.map { key, v in
                key + String(format: " (%.2f, %.2f, %.2f)", v[0], v[1], v[2])
            }
            say("Raw 3D joints at address (x, y, z in metres): " + raw.joined(separator: "; "))
        }
    } else {
        say("")
        say("3D MODEL: Apple's 3D pose request returned nothing for this clip")
    }
}

/// What the second body model said about the chips it ran on.
final class ChipNote: @unchecked Sendable { var said: String? }

// 4b. The second 3D body model (MediaPipe's, in the app as PoseLandmarks), run exactly as the
// app's 3D view runs it: shown the golfer in a square the 2D tracking gives, a left-hander
// flipped side to side on the way in and back on the way out.
if let a = metrics.addressTime, let t = metrics.topTime, let i = metrics.impactTime {
    let beside = URL(fileURLWithPath: CommandLine.arguments[0] + ".PoseLandmarks.mlpackage")
    if let named = ProcessInfo.processInfo.environment["POSE_MODEL"], !named.isEmpty {
        BodyModel3D.packageURL = URL(fileURLWithPath: named)
    } else if FileManager.default.fileExists(atPath: beside.path) {
        BodyModel3D.packageURL = beside
    }
    say("")
    if !BodyModel3D.isAvailable {
        say("SECOND 3D MODEL: not beside this tool, so not run")
    } else {
        let lefty = metrics.detectedLeftHanded == true
        let began = Date()
        let times = Pose3DExtractor.sampleTimes(address: a, top: t, impact: i)
        do {
            let chips = ChipNote()
            let second = try await BodyModel3D.extract(url: videoURL, times: times, pose: pose, leftHanded: lefty,
                                                       note: { chips.said = $0 }, progress: { _ in })
            if let said = chips.said { say(said) }
            let took = Date().timeIntervalSince(began)
            say(String(format: "SECOND 3D MODEL: %d of %d frames, %.1f s to run%@", second.frames.count, times.count, took,
                       lefty ? ", shown flipped (left-handed)" : ""))
            var report: [String: Any] = ["frames": second.frames.count, "asked": times.count, "seconds": took, "flipped": lefty]
            if let first = second.frames.first, let last = second.frames.last {
                report["startsLate"] = first.t - a
                report["reachesImpact"] = last.t >= i - 0.02
                let topIndex = second.index(nearest: t)
                let impactIndex = second.index(nearest: i)
                let sign = Kinematics.turnSign(second, topIndex: topIndex)
                func describe(_ label: String, _ key: String, _ index: Int?) {
                    guard let index else { return }
                    let angles = Kinematics.angles(second, at: index, sign: sign)
                    say("\(label): pelvis turn \(fmt(angles.pelvisTurn, 0))°, chest turn \(fmt(angles.chestTurn, 0))°, difference \(fmt(angles.xFactor, 0))°, forward bend \(fmt(angles.chestBend, 0))°, side bend \(fmt(angles.sideBend, 0))°")
                    var row: [String: Double] = [:]
                    if let v = angles.pelvisTurn { row["pelvisTurn"] = v }
                    if let v = angles.chestTurn { row["chestTurn"] = v }
                    if let v = angles.chestBend { row["forwardBend"] = v }
                    if let v = angles.sideBend { row["sideBend"] = v }
                    report[key] = row
                }
                describe("Address", "address", 0)
                describe("Top", "top", topIndex)
                describe("Impact", "impact", impactIndex)
                // The line from the right shoulder to the left at address, across the picture
                // and toward the camera: a flipped left-hander must come back as a
                // left-hander (the mirror image of the swing), not as the picture shown.
                if let l = first.joints["leftShoulder"], let r = first.joints["rightShoulder"], l.count == 3, r.count == 3 {
                    report["shoulderLine"] = [Double(l[0] - r[0]), Double(l[2] - r[2])]
                }
            }
            if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: outURL.appendingPathComponent("body3d.json"))
            }
            if let data = try? JSONEncoder().encode(second) {
                try? data.write(to: outURL.appendingPathComponent("body3d-track.json"))
            }
        } catch {
            say("SECOND 3D MODEL: failed (\(error))")
        }
    }
}

// 5. Pictures
let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
generator.maximumSize = CGSize(width: 1080, height: 1080)

let bones: [(Joint, Joint)] = [
    (.neck, .leftShoulder), (.neck, .rightShoulder),
    (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
    (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
    (.leftShoulder, .leftHip), (.rightShoulder, .rightHip), (.leftHip, .rightHip),
    (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
    (.rightHip, .rightKnee), (.rightKnee, .rightAnkle), (.nose, .neck)
]

func save(_ image: CGImage, _ name: String) {
    let url = outURL.appendingPathComponent(name)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    CGImageDestinationFinalize(destination)
}

/// The app's swing line drawn the way the swing screen draws it (TraceDrawing.swift): a glowing
/// line, blue going back, lime coming down, white through the ball. `upTo` nil draws all of it.
func drawSwingLine(_ context: CGContext, _ trace: SwingTrace, upTo time: Double?, width w: Int, height h: Int) {
    func place(_ p: SwingTrace.Point) -> CGPoint { CGPoint(x: p.x * Double(w), y: (1 - p.y) * Double(h)) }
    let thick = max(3, CGFloat(min(w, h)) * 0.012)
    let colours: [(CGFloat, CGFloat, CGFloat)] = [(0.224, 0.784, 0.941), (0.776, 0.957, 0.196), (1, 1, 1)]
    for part in SwingTrace.Part.allCases {
        let points = time.map { trace.points(part, upTo: $0) } ?? trace.points(part)
        guard points.count >= 2 else { continue }
        let path = CGMutablePath()
        path.move(to: place(points[0]))
        // Through the middle of each pair of points, so the corners are rounded off.
        for i in 1..<points.count - 1 {
            let here = place(points[i]), next = place(points[i + 1])
            path.addQuadCurve(to: CGPoint(x: (here.x + next.x) / 2, y: (here.y + next.y) / 2), control: here)
        }
        path.addLine(to: place(points[points.count - 1]))
        let c = colours[part.rawValue]
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for (alpha, scale) in [(CGFloat(0.16), CGFloat(3.2)), (0.32, 1.9), (0.95, 1.0)] {
            context.setStrokeColor(red: c.0, green: c.1, blue: c.2, alpha: alpha)
            context.setLineWidth(thick * scale)
            context.addPath(path)
            context.strokePath()
        }
        context.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.75)
        context.setLineWidth(thick * 0.3)
        context.addPath(path)
        context.strokePath()
    }
}

/// The marks frozen at address, as fine white dots: head box, the line behind the backside, the
/// spine line, and the plane line with a ring where the ball is taken to be.
func drawMarks(_ context: CGContext, _ trace: SwingTrace, width w: Int, height h: Int) {
    func place(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * Double(w), y: (1 - y) * Double(h)) }
    let dot = max(2, CGFloat(min(w, h)) * 0.004)
    context.setLineCap(.round)
    context.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.9)
    context.setLineWidth(dot)
    context.setLineDash(phase: 0, lengths: [0.1, dot * 3.2])
    if let box = trace.headBox {
        let rect = CGRect(x: box.x * Double(w), y: (1 - box.y - box.height) * Double(h), width: box.width * Double(w), height: box.height * Double(h))
        context.addPath(CGPath(roundedRect: rect, cornerWidth: rect.width * 0.18, cornerHeight: rect.width * 0.18, transform: nil))
        context.strokePath()
    }
    for line in [trace.hipLine, trace.spineLine, trace.plane?.line] {
        guard let line else { continue }
        context.move(to: place(line.x1, line.y1))
        context.addLine(to: place(line.x2, line.y2))
        context.strokePath()
    }
    if let plane = trace.plane {
        let centre = place(plane.ball.x, plane.ball.y)
        let radius = max(5, CGFloat(min(w, h)) * 0.014)
        if plane.ball.isExact { context.setLineDash(phase: 0, lengths: []) }
        context.strokeEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
    }
    context.setLineDash(phase: 0, lengths: [])
}

func picture(at time: Double, name: String, annotate: Bool, wholeLine: Bool = false) async {
    let safe = max(0, min(duration - 0.02, time))
    guard let image = try? await generator.image(at: CMTime(seconds: safe, preferredTimescale: 600)).image else { return }
    guard annotate else { save(image, name); return }
    let w = image.width, h = image.height
    guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * CGFloat(w), y: (1 - p.y) * CGFloat(h)) }
    func stroke(_ a: CGPoint, _ b: CGPoint, _ r: CGFloat, _ g: CGFloat, _ bl: CGFloat, _ width: CGFloat) {
        context.setStrokeColor(red: r, green: g, blue: bl, alpha: 1)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.move(to: point(a))
        context.addLine(to: point(b))
        context.strokePath()
    }
    let scale = CGFloat(h) / 640

    // The swing line as the app draws it. The whole of it with the marks for the one picture
    // that stands for the swing screen; otherwise as much as has been swung so far.
    if wholeLine, let trace {
        drawMarks(context, trace, width: w, height: h)
        drawSwingLine(context, trace, upTo: nil, width: w, height: h)
        if let result = context.makeImage() { save(result, name) }
        return
    }
    if let trace {
        drawSwingLine(context, trace, upTo: safe, width: w, height: h)
    } else if let start = metrics.addressTime {
        // No swing line could be made: the tracker's own hand positions, joined up as they come.
        let top = metrics.topTime ?? .infinity
        var last: (CGPoint, Double)?
        for frame in pose.frames where frame.t >= start && frame.t <= min(safe, metrics.impactTime ?? .infinity) {
            let l = frame.point(.leftWrist), r = frame.point(.rightWrist)
            let hands: CGPoint
            if let l, let r { hands = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2) }
            else if let one = l ?? r { hands = one } else { continue }
            if let last {
                if frame.t <= top { stroke(last.0, hands, 0.2, 0.5, 1, 2 * scale) } else { stroke(last.0, hands, 1, 0.6, 0, 2 * scale) }
            }
            last = (hands, frame.t)
        }
    }
    // Skeleton
    if let frame = pose.frame(nearest: safe), abs(frame.t - safe) < 0.1 {
        for (a, b) in bones {
            if let pa = frame.point(a), let pb = frame.point(b) { stroke(pa, pb, 0.1, 0.9, 0.3, 1.5 * scale) }
        }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        for joint in Joint.allCases {
            if let p = frame.point(joint) {
                let v = point(p)
                context.fillEllipse(in: CGRect(x: v.x - 2 * scale, y: v.y - 2 * scale, width: 4 * scale, height: 4 * scale))
            }
        }
    }
    // Club guess: yellow when confident, red when not.
    if let club, let f = club.frame(nearest: safe), abs(f.t - safe) < 0.06 {
        let tip = club.tip(f)
        if f.conf >= 0.3 { stroke(CGPoint(x: f.hx, y: f.hy), tip, 1, 0.95, 0, 2.5 * scale) }
        else { stroke(CGPoint(x: f.hx, y: f.hy), tip, 1, 0.2, 0.2, 1.5 * scale) }
    }
    if let result = context.makeImage() { save(result, name) }
}

if let a = metrics.addressTime, let t = metrics.topTime, let i = metrics.impactTime {
    let positions: [(String, Double)] = [
        ("1-address", a),
        ("2-mid-backswing", metrics.midBackswingTime ?? (a + (t - a) * 0.55)),
        ("3-top", t),
        ("4-mid-downswing", metrics.midDownswingTime ?? (t + (i - t) * 0.6)),
        ("5-impact", i),
        ("6-finish", metrics.finishTime ?? (i + (i - t) * 2.5))
    ]
    for (name, time) in positions {
        await picture(at: time, name: "position-\(name).jpg", annotate: true)
    }
    // What the app's swing screen shows when it opens: the golfer at address, the whole swing
    // line, the dotted marks and the plane line.
    await picture(at: a, name: "swing-line.jpg", annotate: true, wholeLine: true)
    // Club tracking through the downswing, where it matters and is hardest.
    for k in 0..<8 {
        let time = t + (i - t) * Double(k) / 7
        await picture(at: time, name: String(format: "club-downswing-%d.jpg", k + 1), annotate: true)
    }
    // Clean frames for labelling the clubhead later.
    var index: [[String: Any]] = []
    for k in 0..<16 {
        let time = a + (i + (i - t) * 0.5 - a) * Double(k) / 15
        let name = String(format: "label-%02d.jpg", k + 1)
        await picture(at: time, name: name, annotate: false)
        index.append(["file": name, "time": time])
    }
    if let data = try? JSONSerialization.data(withJSONObject: index, options: [.prettyPrinted]) {
        try? data.write(to: outURL.appendingPathComponent("label-frames.json"))
    }
} else {
    // No swing found: show what the tracker saw at a few moments so we can tell why.
    for k in 0..<6 {
        await picture(at: duration * (Double(k) + 0.5) / 6, name: String(format: "sample-%d.jpg", k + 1), annotate: true)
    }
}

// The dress rehearsal also makes the app's "clip with body lines" from this video, the only
// place that code runs before a phone, and says how the copy compares with the original.
// Left out for real videos: it is not needed for measuring and would use Mac-minutes.
if ProcessInfo.processInfo.environment["REHEARSE_EXPORT"] != nil {
    say("")
    say("CLIP WITH BODY LINES")
    /// How many pictures a file holds, and how its colours are described.
    func contents(_ url: URL) async -> (frames: Int, seconds: Double, curve: String, codec: String, first: Double, last: Double) {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let reader = try? AVAssetReader(asset: asset) else { return (0, 0, "?", "?", 0, 0) }
        let seconds = (try? await asset.load(.duration).seconds) ?? 0
        var curve = "not said", codec = "?"
        if let description = (try? await track.load(.formatDescriptions))?.first {
            let sub = CMFormatDescriptionGetMediaSubType(description)
            codec = String(bytes: [24, 16, 8, 0].map { UInt8((sub >> $0) & 0xff) }, encoding: .ascii) ?? "?"
            if let value = CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String {
                curve = value
            }
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(output) else { return (0, seconds, curve, codec, 0, 0) }
        reader.add(output)
        guard reader.startReading() else { return (0, seconds, curve, codec, 0, 0) }
        // When the first and the last picture are shown (they are not stored in that order).
        var frames = 0, first = Double.infinity, last = -Double.infinity
        while let sample = output.copyNextSampleBuffer() {
            guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
            frames += 1
            let shown = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if shown.isFinite {
                first = min(first, shown)
                last = max(last, shown)
            }
        }
        return (frames, seconds, curve, codec, first.isFinite ? first : 0, last.isFinite ? last : 0)
    }
    /// One picture of a file as a screen would show it: its size, how bright it is on average,
    /// how much that varies, and at how many of the body's joints it is white (the lines' dots).
    func look(_ url: URL, at time: Double, joints: [CGPoint]) async -> (width: Int, height: Int, mean: Double, spread: Double, white: Int)? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 960, height: 960)
        guard let image = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image else { return nil }
        let w = image.width, h = image.height
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var sum = 0.0, squares = 0.0
        for i in 0..<(w * h) {
            let r = Double(bytes[i * 4]), g = Double(bytes[i * 4 + 1]), b = Double(bytes[i * 4 + 2])
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            sum += luma
            squares += luma * luma
        }
        // The body tracking counts from the top of the picture, as the rows here do.
        var white = 0
        for joint in joints {
            let x = Int(joint.x * CGFloat(w)), y = Int(joint.y * CGFloat(h))
            guard x >= 0, x < w, y >= 0, y < h else { continue }
            let i = (y * w + x) * 4
            if bytes[i] > 185, bytes[i + 1] > 185, bytes[i + 2] > 185 { white += 1 }
        }
        let n = Double(w * h), mean = sum / n
        return (w, h, mean, max(0, squares / n - mean * mean).squareRoot(), white)
    }
    do {
        let began = Date()
        let made = try await OverlayExport.make(url: videoURL, track: pose) { _ in }
        let source = await contents(videoURL), copy = await contents(made.url)
        // Looked at while the golfer stands still, so the dots are where the tracking has them.
        let moment = metrics.addressTime ?? duration / 4
        let joints: [CGPoint] = pose.frame(nearest: moment).map { frame in Joint.allCases.compactMap { frame.point($0) } } ?? []
        let before = await look(videoURL, at: moment, joints: joints), after = await look(made.url, at: moment, joints: joints)
        say(String(format: "  made in %.1f s: %d pictures (the original: %d), %.2f s (the original: %.2f)",
                   Date().timeIntervalSince(began), copy.frames, source.frames, copy.seconds, source.seconds))
        say("  colour curve \(copy.curve), codec \(copy.codec) (the original: \(source.curve), \(source.codec))")
        var report: [String: Any] = ["frames": copy.frames, "sourceFrames": source.frames, "written": made.frames,
                                     "seconds": copy.seconds, "sourceSeconds": source.seconds,
                                     "curve": copy.curve, "sourceCurve": source.curve, "codec": copy.codec]
        if let before, let after {
            say(String(format: "  on screen %d x %d (the original: %d x %d), brightness %.0f of 255, varying by %.0f (the original: %.0f, by %.0f)",
                       after.width, after.height, before.width, before.height, after.mean, after.spread, before.mean, before.spread))
            say("  white dots found at \(after.white) of \(joints.count) joints (the original is white at \(before.white))")
            report["width"] = after.width; report["height"] = after.height
            report["sourceWidth"] = before.width; report["sourceHeight"] = before.height
            report["brightness"] = after.mean; report["sourceBrightness"] = before.mean
            report["spread"] = after.spread; report["sourceSpread"] = before.spread
            report["white"] = after.white; report["sourceWhite"] = before.white; report["joints"] = joints.count
        } else {
            say("  no picture could be taken from one of the two files")
        }
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: outURL.appendingPathComponent("export.json"))
        }
        try? FileManager.default.removeItem(at: made.url)
    } catch {
        say("  FAILED: \(error.localizedDescription)")
        let report: [String: Any] = ["failed": error.localizedDescription]
        if let data = try? JSONSerialization.data(withJSONObject: report) {
            try? data.write(to: outURL.appendingPathComponent("export.json"))
        }
    }

    // The same for taking the sound out of a clip, which the app does to every clip it saves
    // unless told to keep the sound. Only a clip that has sound says anything here.
    say("")
    say("SOUND REMOVAL")
    func turnNote(_ url: URL) async -> [Double] {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let t = try? await track.load(.preferredTransform) else { return [] }
        return [t.a, t.b, t.c, t.d, t.tx, t.ty].map { Double($0) }
    }
    func bytes(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
    }
    let had = ((try? await asset.loadTracks(withMediaType: .audio)) ?? []).count
    var sound: [String: Any] = ["had": had]
    switch await SoundStrip.silentCopy(of: videoURL) {
    case .alreadySilent:
        say("  this clip has no sound: nothing to remove")
    case .failed(let why):
        say("  FAILED: \(why)")
        sound["failed"] = why
    case .made(let silentURL, let startsAt):
        let left = ((try? await AVURLAsset(url: silentURL).loadTracks(withMediaType: .audio)) ?? []).count
        let source = await contents(videoURL), copy = await contents(silentURL)
        let sameTurn = await turnNote(videoURL) == turnNote(silentURL)
        say("  sound tracks: \(left) (the original: \(had))")
        say(String(format: "  %d pictures, the first shown at %.3f s and the last at %.3f s (the original: %d, %.3f and %.3f)",
                   copy.frames, copy.first, copy.last, source.frames, source.first, source.last))
        say("  turn note \(sameTurn ? "the same" : "DIFFERENT"), \(bytes(silentURL)) bytes (the original: \(bytes(videoURL))), picture starts at \(String(format: "%.3f", startsAt)) s")
        sound["left"] = left
        sound["frames"] = copy.frames; sound["sourceFrames"] = source.frames
        sound["first"] = copy.first; sound["sourceFirst"] = source.first
        sound["last"] = copy.last; sound["sourceLast"] = source.last
        sound["sameTurn"] = sameTurn
        sound["bytes"] = bytes(silentURL); sound["sourceBytes"] = bytes(videoURL)
        try? FileManager.default.removeItem(at: silentURL)
    }
    if let data = try? JSONSerialization.data(withJSONObject: sound, options: [.prettyPrinted, .sortedKeys]) {
        try? data.write(to: outURL.appendingPathComponent("sound.json"))
    }
}

say("")
say(String(format: "Total time %.1f s", Date().timeIntervalSince(started)))
finish()
