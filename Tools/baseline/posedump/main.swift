import Foundation
import AVFoundation
import CoreGraphics
import ImageIO

// Runs the app's real body tracking (PoseExtractor.swift, Apple's Vision model) over a folder of
// reference swing clips and saves only the joint positions, as numbers. No video is kept.
// usage: posedump <videos folder> <output folder> <shard> <shards> <limit> <labels.tsv> <sheets> [views]
// "views" is a comma-separated list of camera angles to keep (for example down-the-line,face-on).
//
// Every person the tracker saw is saved, not only the one the app chose as the golfer, so a
// better way of choosing can be measured later without tracking the clips again:
//   t, p    times and joints of the person the app chose (as before)
//   ct, o   times of every frame with anybody in it, and the other people in each of those frames
//
// Output: poses/<id>.json for every clip, and sheets/<id>.jpg for the first few (the labelled key
// moments side by side with the skeleton drawn on, to check the tracking by eye).

let args = CommandLine.arguments
guard args.count >= 8 else {
    print("usage: posedump <videos folder> <output folder> <shard> <shards> <limit> <labels.tsv> <sheets>")
    exit(2)
}
let videosURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])
let shard = Int(args[3]) ?? 0
let shards = max(1, Int(args[4]) ?? 1)
let limit = Int(args[5]) ?? 0
let sheetCount = Int(args[7]) ?? 0
let wantedViews = args.count > 8 ? Set(args[8].split(separator: ",").map(String.init)) : []

let posesURL = outURL.appendingPathComponent("poses")
let sheetsURL = outURL.appendingPathComponent("sheets")
try FileManager.default.createDirectory(at: posesURL, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: sheetsURL, withIntermediateDirectories: true)

// Labelled key moments (frame numbers within the clip), used only to choose frames for the sheets.
var events: [Int: [Int]] = [:]
var views: [Int: String] = [:]
if let text = try? String(contentsOfFile: args[6], encoding: .utf8) {
    for line in text.split(separator: "\n").dropFirst() {
        let cells = line.split(separator: "\t").map(String.init)
        guard cells.count >= 7, let id = Int(cells[0]) else { continue }
        events[id] = cells[6].split(separator: ",").compactMap { Int($0) }
        views[id] = cells[1]
    }
}

var ids: [Int] = []
for name in (try? FileManager.default.contentsOfDirectory(atPath: videosURL.path)) ?? [] where name.hasSuffix(".mp4") {
    if let id = Int(name.dropLast(4)) { ids.append(id) }
}
ids.sort()
if !wantedViews.isEmpty { ids = ids.filter { wantedViews.contains(views[$0] ?? "") } }
if limit > 0 {
    // Spread a small trial evenly through the set so it sees every camera angle and speed.
    let step = max(1, ids.count / limit)
    ids = Array(stride(from: 0, to: ids.count, by: step).map { ids[$0] }.prefix(limit))
}
ids = ids.enumerated().filter { $0.offset % shards == shard }.map { $0.element }
print("posedump: \(ids.count) clips in shard \(shard) of \(shards)")

let bones: [(Joint, Joint)] = [
    (.neck, .leftShoulder), (.neck, .rightShoulder),
    (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
    (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
    (.leftShoulder, .leftHip), (.rightShoulder, .rightHip), (.leftHip, .rightHip),
    (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
    (.rightHip, .rightKnee), (.rightKnee, .rightAnkle), (.nose, .neck)
]

func sheet(id: Int, asset: AVURLAsset, pose: PoseTrack, fps: Double, duration: Double) async {
    guard let frames = events[id], !frames.isEmpty else { return }
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let cell = 320
    guard let context = CGContext(data: nil, width: cell * frames.count, height: cell, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    for (k, frameNumber) in frames.enumerated() {
        let time = max(0, min(duration - 0.01, Double(frameNumber) / fps))
        guard let image = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 6000)).image else { continue }
        let origin = CGFloat(k * cell)
        context.draw(image, in: CGRect(x: origin, y: 0, width: CGFloat(cell), height: CGFloat(cell)))
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: origin + p.x * CGFloat(cell), y: (1 - p.y) * CGFloat(cell)) }
        guard let frame = pose.frame(nearest: time), abs(frame.t - time) < 0.6 / fps else { continue }
        context.setStrokeColor(red: 0.1, green: 0.9, blue: 0.3, alpha: 1)
        context.setLineWidth(2)
        for (a, b) in bones {
            if let pa = frame.point(a), let pb = frame.point(b) {
                context.move(to: point(pa))
                context.addLine(to: point(pb))
                context.strokePath()
            }
        }
        for (joint, colour) in [(Joint.leftWrist, (1.0, 0.3, 0.3)), (Joint.rightWrist, (0.3, 0.6, 1.0)), (Joint.nose, (1.0, 1.0, 0.2))] {
            if let p = frame.point(joint) {
                let v = point(p)
                context.setFillColor(red: colour.0, green: colour.1, blue: colour.2, alpha: 1)
                context.fillEllipse(in: CGRect(x: v.x - 4, y: v.y - 4, width: 8, height: 8))
            }
        }
    }
    guard let result = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(sheetsURL.appendingPathComponent("\(id).jpg") as CFURL,
                                                            "public.jpeg" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, result, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
    CGImageDestinationFinalize(destination)
}

let started = Date()
var done = 0, failed = 0, totalFrames = 0
for (n, id) in ids.enumerated() {
    let url = videosURL.appendingPathComponent("\(id).mp4")
    let asset = AVURLAsset(url: url)
    guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first else {
        print("clip \(id): could not open as a video")
        failed += 1
        continue
    }
    let duration = (try? await asset.load(.duration).seconds) ?? 0
    let fps = Double((try? await videoTrack.load(.nominalFrameRate)) ?? 0)
    let size = (try? await videoTrack.load(.naturalSize)) ?? .zero
    let clipStart = Date()
    let pose: PoseTrack
    let crowd: [CrowdFrame]
    do {
        let all = try await PoseExtractor.extractCrowd(url: url, targetFPS: 1000) { _ in }
        crowd = all.frames
        pose = PoseTrack(aspect: all.aspect, frames: PersonPicker.pick(all.frames, aspect: all.aspect))
    } catch {
        print("clip \(id): body tracking failed: \(error.localizedDescription)")
        failed += 1
        continue
    }
    let expected = Int((duration * fps).rounded())
    func packed(_ joints: [String: JointPoint]) -> [Int] {
        var row: [Int] = []
        for joint in Joint.allCases {
            if let p = joints[joint.rawValue] {
                row += [Int((p.x * 10000).rounded()), Int((p.y * 10000).rounded()), Int((p.c * 100).rounded())]
            } else {
                row += [0, 0, 0]
            }
        }
        return row
    }
    func stamp(_ t: Double) -> Int { Int((t * 100000).rounded()) }
    var rows: [[Int]] = []
    var wrists = 0
    var chosen: [Int: [Int]] = [:]
    for frame in pose.frames {
        let row = packed(frame.joints)
        if frame.point(.leftWrist) != nil || frame.point(.rightWrist) != nil { wrists += 1 }
        rows.append(row)
        chosen[stamp(frame.t)] = row
    }
    var others: [[[Int]]] = []
    var crowded = 0
    for frame in crowd {
        let mine = chosen[stamp(frame.t)]
        let rest = frame.bodies.map(packed).filter { $0 != mine }
        if !rest.isEmpty { crowded += 1 }
        others.append(rest)
    }
    let record: [String: Any] = [
        "id": id, "fps": fps, "frames": expected, "w": Int(size.width), "h": Int(size.height), "aspect": pose.aspect,
        "t": pose.frames.map { stamp($0.t) }, "p": rows,
        "ct": crowd.map { stamp($0.t) }, "o": others
    ]
    if let data = try? JSONSerialization.data(withJSONObject: record) {
        try? data.write(to: posesURL.appendingPathComponent("\(id).json"))
    }
    done += 1
    totalFrames += pose.frames.count
    if n < 20 || n % 25 == 0 {
        print(String(format: "clip %d: %.2f fps, %d×%d, golfer in %d of %d frames, wrists in %d, other people in %d, %.1f s",
                     id, fps, Int(size.width), Int(size.height), pose.frames.count, expected, wrists, crowded,
                     Date().timeIntervalSince(clipStart)))
    }
    if n < sheetCount { await sheet(id: id, asset: asset, pose: pose, fps: fps, duration: duration) }
}
let elapsed = Date().timeIntervalSince(started)
print(String(format: "posedump: %d clips tracked, %d failed, %d frames, %.0f s (%.0f frames a second)",
             done, failed, totalFrames, elapsed, Double(totalFrames) / max(1, elapsed)))
