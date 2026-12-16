import Foundation
import AVFoundation

// The 3D check: runs the app's own 3D body reading (Apple's 3D pose request, through
// `Pose3DExtractor`) on professional reference swings, at the moments marked by hand in GolfDB,
// and prints what it reads for each: turn of the pelvis and chest, the bends, where the hips are.
// Professionals' turn at the top is well known from motion capture, so this shows which of the
// 3D numbers can be trusted, from which camera angle. Mac only. Nothing is saved but the numbers
// in the job's log.
//
// usage: pose3d <folder of clips> <labels.tsv> <clips per camera angle>

let arguments = CommandLine.arguments
guard arguments.count >= 4, let perView = Int(arguments[3]) else {
    print("usage: pose3d <folder of clips> <labels.tsv> <clips per camera angle>")
    exit(2)
}

struct Clip {
    var id: String
    var view: String
    var slow: Bool
    var club: String
    var events: [Int]       // address, toe-up, mid-backswing, top, mid-downswing, impact, mid-follow-through, finish
}

var clips: [Clip] = []
let table = try String(contentsOfFile: arguments[2], encoding: .utf8)
for line in table.split(separator: "\n").dropFirst() {
    let fields: [String] = line.split(separator: "\t", omittingEmptySubsequences: false).map { String($0) }
    guard fields.count >= 7 else { continue }
    let events: [Int] = fields[6].split(separator: ",").compactMap { Int($0) }
    guard events.count == 8 else { continue }
    clips.append(Clip(id: fields[0], view: fields[1], slow: fields[2] == "1", club: fields[3], events: events))
}

// Every clip file under the folder, by its number.
var files: [String: URL] = [:]
if let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: arguments[1]), includingPropertiesForKeys: nil) {
    for case let url as URL in walker where url.pathExtension.lowercased() == "mp4" {
        files[url.deletingPathExtension().lastPathComponent] = url
    }
}

/// The same clips every run: spread evenly through the ones filmed from this angle.
func chosen(_ view: String) -> [Clip] {
    let all: [Clip] = clips.filter { $0.view == view && files[$0.id] != nil }
    guard perView > 0, all.count > perView else { return all }
    var out: [Clip] = []
    for k in 0..<perView { out.append(all[k * all.count / perView]) }
    return out
}

func text(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "" }
    return String(format: "%.1f", value)
}
func place(_ hips: [Float]?) -> String {
    guard let hips, hips.count == 3 else { return "" }
    return String(format: "%.3f,%.3f,%.3f", hips[0], hips[1], hips[2])
}
/// Length of the line between two joints, across the picture only and in full.
func widths(_ frame: Pose3DFrame, _ a: String, _ b: String) -> String {
    guard let p = frame.joints[a], let q = frame.joints[b], p.count == 3, q.count == 3 else { return "" }
    let dx = Double(q[0] - p[0]), dy = Double(q[1] - p[1]), dz = Double(q[2] - p[2])
    return String(format: "%.3f,%.3f,%.3f", dx, dy, dz)
}

print(["ROW3D", "id", "view", "club", "slow", "pictures", "found", "addressSeen",
       "addressBend", "addressSide",
       "topPelvis", "topChest", "topBend", "topSide",
       "impactPelvis", "impactChest", "impactBend", "impactSide",
       "hipsAddress", "hipsTop", "hipsImpact",
       "shouldersAddress", "shouldersTop", "hipLineAddress", "hipLineTop"].joined(separator: "\t"))

let started = Date()
var done = 0
for view in ["down-the-line", "face-on"] {
    for clip in chosen(view) {
        guard let url = files[clip.id] else { continue }
        let asset = AVURLAsset(url: url)
        guard let video = try? await asset.loadTracks(withMediaType: .video).first,
              let rate = try? await video.load(.nominalFrameRate), rate > 1 else { continue }
        let fps = Double(rate)
        // The marked moments and the halfway points between them, so turn is followed round
        // without a jump. Each is asked for a little inside its own picture.
        var frames: [Double] = []
        for k in 0..<clip.events.count {
            frames.append(Double(clip.events[k]))
            if k + 1 < clip.events.count { frames.append(Double(clip.events[k] + clip.events[k + 1]) / 2) }
        }
        let times: [Double] = frames.map { ($0.rounded(.down) + 0.3) / fps }
        let address = times[0], top = (Double(clip.events[3]) + 0.3) / fps, impact = (Double(clip.events[5]) + 0.3) / fps

        for size in ["as-is", "enlarged"] {
            let enlargeTo: Int? = size == "enlarged" ? 960 : nil
            guard let track = try? await Pose3DExtractor.extract(url: url, times: times, enlargeTo: enlargeTo, progress: { _ in }),
                  !track.frames.isEmpty else {
                print(["ROW3D", clip.id, clip.view, clip.club, clip.slow ? "1" : "0", size, "0", "0"].joined(separator: "\t"))
                continue
            }
            // A moment counts only if the body was found in that very picture.
            func index(_ time: Double) -> Int? {
                guard let i = track.index(nearest: time), abs(track.frames[i].t - time) < 0.8 / fps else { return nil }
                return i
            }
            let addressIndex = index(address), topIndex = index(top), impactIndex = index(impact)
            let sign = Kinematics.turnSign(track, topIndex: topIndex)
            func angles(_ i: Int?) -> BodyAngles { i.map { Kinematics.angles(track, at: $0, sign: sign) } ?? BodyAngles() }
            let atAddress = angles(addressIndex), atTop = angles(topIndex), atImpact = angles(impactIndex)
            func frame(_ i: Int?) -> Pose3DFrame? { i.map { track.frames[$0] } }
            var row: [String] = ["ROW3D", clip.id, clip.view, clip.club, clip.slow ? "1" : "0", size,
                                 String(track.frames.count), addressIndex == 0 ? "1" : "0"]
            row += [text(atAddress.chestBend), text(atAddress.sideBend)]
            row += [text(atTop.pelvisTurn), text(atTop.chestTurn), text(atTop.chestBend), text(atTop.sideBend)]
            row += [text(atImpact.pelvisTurn), text(atImpact.chestTurn), text(atImpact.chestBend), text(atImpact.sideBend)]
            row += [place(frame(addressIndex)?.hips), place(frame(topIndex)?.hips), place(frame(impactIndex)?.hips)]
            row += [frame(addressIndex).map { widths($0, "leftShoulder", "rightShoulder") } ?? "",
                    frame(topIndex).map { widths($0, "leftShoulder", "rightShoulder") } ?? "",
                    frame(addressIndex).map { widths($0, "leftHip", "rightHip") } ?? "",
                    frame(topIndex).map { widths($0, "leftHip", "rightHip") } ?? ""]
            print(row.joined(separator: "\t"))
        }
        done += 1
        if done % 25 == 0 {
            print(String(format: "… %d clips in %.0f s", done, Date().timeIntervalSince(started)))
        }
    }
}
print(String(format: "3D CHECK: %d clips read in %.0f s", done, Date().timeIntervalSince(started)))
