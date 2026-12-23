import Foundation
import AVFoundation
import CoreVideo

// Dress rehearsal for the ball's numbers. Made-up shots (SwingLab/Analysis/SyntheticBall.swift)
// are written as a phone writes video: 240 pictures a second, HEVC, stored on its side with
// the phone's own note that the picture is upright. Each clip is then measured by the app's
// own code through the app's own video reader (BallMeasure, LumaReader), which the Linux tests
// cannot run, and the answer is compared with the shot that was drawn. It shows the app's
// reading of a video file is right. It is not a real ball: no real shot is in it.
//
// Built by Tools/analyze/build.sh /tmp/ballclip Tools/ballclip/main.swift
// usage: ballclip <folder for the clips>

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/ballclips")
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok: \(what)" : "  FAIL: \(what)")
    if !ok { failures += 1 }
}

/// Writes the made-up shot as a phone would record it.
func write(_ shot: SyntheticBall, seconds: Double, to url: URL) async -> Bool {
    try? FileManager.default.removeItem(at: url)
    // A phone stores an upright picture lying on its side.
    let storedWidth = shot.height, storedHeight = shot.width
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: storedWidth, AVVideoHeightKey: storedHeight,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 40_000_000, AVVideoExpectedSourceFrameRateKey: Int(shot.fps)]
    ]
    guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return false }
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = false
    // A phone's slow-motion video keeps its times to a fine tick. Left to itself the writer may
    // round them to a 600th of a second, which moves a fast ball several widths.
    input.mediaTimeScale = 2400
    // The iPhone's own note for portrait video: a quarter turn clockwise, moved back into view.
    input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: CGFloat(storedHeight), ty: 0)
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        kCVPixelBufferWidthKey as String: storedWidth, kCVPixelBufferHeightKey as String: storedHeight
    ])
    writer.add(input)
    guard writer.startWriting() else { print("  could not start writing: \(writer.error?.localizedDescription ?? "no reason given")"); return false }
    writer.startSession(atSourceTime: .zero)
    let whole = BallRegion(x0: 0, y0: 0, x1: Double(shot.width), y1: Double(shot.height), pictureWidth: shot.width, pictureHeight: shot.height)
    let behind = shot.backdrop(whole)
    let count = Int(seconds * shot.fps)
    for frame in 0..<count {
        let picture = shot.picture(frame: frame, region: whole, backdrop: behind)
        guard let pool = adaptor.pixelBufferPool else { print("  no picture pool"); return false }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { return false }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)?.assumingMemoryBound(to: UInt8.self) {
            let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
            picture.pixels.withUnsafeBufferPointer { src in
                for sy in 0..<storedHeight {
                    let xu = storedHeight - 1 - sy
                    for sx in 0..<storedWidth { luma[sy * row + sx] = src[sx * shot.width + xu] }
                }
            }
        }
        if let colour = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) {
            memset(colour, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * CVPixelBufferGetHeightOfPlane(buffer, 1))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) }
        if !adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(shot.fps))) {
            print("  writing stopped after \(frame) pictures: \(writer.error?.localizedDescription ?? "no reason given")")
            return false
        }
    }
    input.markAsFinished()
    await writer.finishWriting()
    return writer.status == .completed
}

/// A golfer's joints placed where one would stand for this shot: all the measuring needs of
/// the body is where the feet and hips are and how long the torso is.
func golfer(for shot: SyntheticBall, seconds: Double) -> PoseTrack {
    let rest = shot.rest
    let w = Double(shot.width), h = Double(shot.height)
    let torso = rest.diameter * 0.5 / BallFlight.ballDiameter
    // Down the line the golfer stands to one side of the ball; face-on behind it, further
    // from the camera and so higher in the picture.
    let hipX = shot.faceOn ? rest.x : rest.x + shot.golferSide * 1.9 * torso
    let ankleY = shot.faceOn ? rest.y - 0.45 * torso : rest.y - 0.1 * torso
    let spread = shot.faceOn ? 0.45 * torso : 0.08 * torso
    let bend = shot.faceOn ? 0 : shot.golferSide * 0.45 * torso
    let reach = shot.faceOn ? torso : 0.9 * torso
    func joint(_ x: Double, _ y: Double) -> JointPoint { JointPoint(x: x / w, y: y / h, c: 0.9) }
    let joints: [String: JointPoint] = [
        Joint.leftAnkle.rawValue: joint(hipX - spread, ankleY), Joint.rightAnkle.rawValue: joint(hipX + spread, ankleY),
        Joint.leftKnee.rawValue: joint(hipX - spread, ankleY - 0.85 * torso), Joint.rightKnee.rawValue: joint(hipX + spread, ankleY - 0.85 * torso),
        Joint.leftHip.rawValue: joint(hipX - spread, ankleY - 1.7 * torso), Joint.rightHip.rawValue: joint(hipX + spread, ankleY - 1.7 * torso),
        // Down the line a golfer bends toward the ball: the shoulders are on its side of
        // the hips, which is how the app tells which way the golfer faces.
        Joint.leftShoulder.rawValue: joint(hipX - spread - bend, ankleY - 1.7 * torso - reach), Joint.rightShoulder.rawValue: joint(hipX + spread - bend, ankleY - 1.7 * torso - reach)
    ]
    var frames: [PoseFrame] = []
    var t = 0.0
    while t < seconds {
        frames.append(PoseFrame(t: t, joints: joints))
        t += 1.0 / 60
    }
    return PoseTrack(aspect: w / h, frames: frames)
}

func rehearse(_ name: String, seconds: Double, expectNothing: Bool = false, _ configure: (inout SyntheticBall) -> Void) async -> BallLaunch? {
    var shot = SyntheticBall()
    configure(&shot)
    shot.fly()
    print("\n== \(name)")
    let url = folder.appendingPathComponent(name + ".mov")
    let began = Date()
    guard await write(shot, seconds: seconds, to: url) else {
        check(false, "the clip was written")
        return nil
    }
    let size = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int) ?? 0
    print(String(format: "  clip: %d pictures at %.0f a second, %.1f MB, %.1f s to draw and write", Int(seconds * shot.fps), shot.fps, Double(size) / 1e6, Date().timeIntervalSince(began)))
    // The times the app's reader gives the pictures: a fast ball is only as well timed as they are.
    var worst = 0.0
    var readBack = 0
    try? await LumaReader.read(url: url, targetFPS: 2000) { frame, _ in
        let written: Double = (frame.t * shot.fps).rounded() / shot.fps
        worst = max(worst, abs(frame.t - written))
        readBack += 1
        return true
    }
    print(String(format: "  read back: %d pictures, each within %.3f ms of the time it was written at", readBack, worst * 1000))
    check(readBack == Int(seconds * shot.fps) && worst < 0.0002, "the clip keeps every picture and its time")
    let pose = golfer(for: shot, seconds: seconds)
    // The app's guess at impact is a little out, as the sound of a strike arrives late.
    let guess = expectNothing ? 0.3 : shot.impact + 0.012
    let started = Date()
    guard let outcome = try? await BallMeasure.measure(url: url, impactTime: guess, pose: pose, faceOn: shot.faceOn, camera: shot.camera) else {
        check(false, "the app's reader read the clip")
        return nil
    }
    print(String(format: "  the app: %@ (%.1f s to measure)", outcome.note, Date().timeIntervalSince(started)))
    if expectNothing {
        check(outcome.measured == nil, "no ball is measured when the ball never leaves")
        return nil
    }
    guard let launch = outcome.measured?.launch else {
        check(false, "a launch was measured")
        return nil
    }
    let truthStart: Double = shot.golferSide < 0 ? shot.startDirection : -shot.startDirection
    print(String(format: "  BALLROW %@ speed %.1f of %.1f, launch %.1f of %.1f, start %@ of %@, curve %@, impact %.4f of %.4f, %d pictures, followed %.2f s, %d points on the path",
                 name, launch.speed ?? 0, shot.speed, launch.launchAngle ?? 0, shot.launchAngle,
                 launch.startDirection.map { String(format: "%+.2f", $0) } ?? "-", shot.faceOn ? "-" : String(format: "%+.2f", truthStart),
                 launch.curve.map { String(format: "%+.2f", $0) } ?? "-", launch.impactTime, shot.impact, launch.sightings, launch.followedFor,
                 outcome.measured?.points.count ?? 0))
    check(abs((launch.speed ?? 0) / shot.speed - 1) < 0.06, "speed within 6%")
    check(abs((launch.launchAngle ?? 0) - shot.launchAngle) < 1.5, "launch angle within 1.5 degrees")
    if !shot.faceOn {
        check(abs((launch.startDirection ?? 99) - truthStart) < 0.6, "start direction within 0.6 of a degree")
    }
    check(abs(launch.impactTime - shot.impact) < 0.004, "the moment of the strike within a picture")
    let first = outcome.measured?.points.first
    // A sunlit ball is found by its lit half, so its spot sits a little off the ball's middle.
    let off: Double = shot.sunlit ? 0.45 * shot.rest.diameter : 1.5
    check(abs((first?.x ?? 0) * Double(shot.width) - shot.rest.x) < off && abs((first?.y ?? 0) * Double(shot.height) - shot.rest.y) < off,
          "the path starts at the resting ball, the right way up")
    return launch
}

let right = await rehearse("ball-down-the-line", seconds: 1.15) { _ in }
let left = await rehearse("ball-down-the-line-left-hander", seconds: 1.15) {
    $0.golferSide = 1
    $0.startDirection = -2
    $0.ball = BallFlight.V3(-0.45, -1.1, 4.2)
}
if let right, let left {
    print("\n== a left-hander's shot against its mirror image")
    check(abs((right.speed ?? 0) - (left.speed ?? 9)) < 1.0 && abs((right.startDirection ?? 0) - (left.startDirection ?? 9)) < 0.3
          && abs((right.launchAngle ?? 0) - (left.launchAngle ?? 9)) < 0.3,
          String(format: "the left-hander reads like the right-hander: speed %.1f and %.1f, start %+.2f and %+.2f", left.speed ?? 0, right.speed ?? 0,
                 left.startDirection ?? 0, right.startDirection ?? 0))
}
_ = await rehearse("ball-sunlit-with-club-and-divot", seconds: 0.6) {
    $0.sunlit = true
    $0.debris = 5
    $0.clubHead = 215
    $0.speed = 72
    $0.launchAngle = 11
    $0.startDirection = -3
    $0.lift = 16
    $0.impact = 0.3017
}
let faceOn = await rehearse("ball-face-on", seconds: 0.55) {
    $0.faceOn = true
    $0.ball = BallFlight.V3(0, -1.1, 3.2)
    $0.startDirection = 0
    $0.speed = 55
    $0.launchAngle = 17
    $0.towardRight = -1
}
if let faceOn {
    check(faceOn.speedIsRough && faceOn.startDirection == nil, "face-on speed is marked rough and no direction is claimed")
}
_ = await rehearse("ball-practice-swing", seconds: 0.6, expectNothing: true) { $0.impact = 10 }

// A driving range: balls lying on the grass, and the next golfer, behind ours, striking at
// the same moment. The camera is further back so the next bay is in the picture.
let nextBay = BallFlight.V3(0.45 - 1.9, -1.1, 6.5)
_ = await rehearse("ball-range-next-golfer-strikes-with-us", seconds: 0.75) {
    $0.ball = BallFlight.V3(0.45, -1.1, 6.5)
    $0.rangeBalls = 200
    $0.neighbour = SyntheticBall.Neighbour(ball: nextBay, after: 0)
}
_ = await rehearse("ball-range-practice-swing-as-next-golfer-strikes", seconds: 0.6, expectNothing: true) {
    $0.ball = BallFlight.V3(0.45, -1.1, 6.5)
    $0.rangeBalls = 200
    $0.impact = 10
    $0.neighbour = SyntheticBall.Neighbour(ball: nextBay, after: -9.7)
}

print(failures == 0 ? "\nBALL REHEARSAL: passed" : "\nBALL REHEARSAL: \(failures) CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
