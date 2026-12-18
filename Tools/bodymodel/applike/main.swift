import Foundation

// The second 3D body model run the way the app runs it, over the reference swings, on Linux.
//
// measure.py reads the model through its maker's own code (which finds the golfer itself).
// The app does not carry that code: it shows the model a square worked out from its own 2D
// tracking, flips a left-hander side to side, looks twice and reads the answer with
// BodyModelMaths, then measures with Kinematics. This tool is those same Swift files, with
// the pictures cut and the model run by applike.py in between (Swift cannot run the model
// off a Mac):
//
//   applike squares <poses folder> <labels.tsv> <clips per view> <out folder> [mirrored]
//       for each clip: the swing's moments, whether it reads as left-handed, and the square
//       for each picture the app would read. Squares are in a picture 1000 units high.
//   applike measure <squares folder> <looks folder>
//       reads what the model said about those squares (applike.py's files) and prints the
//       turn and bend at address, top and impact as ROWBM lines, which report.py sums up.
//
// "mirrored": the saved tracking flipped side to side, the same swings made with the other
// hand; applike.py flips the pictures to match.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

let args = CommandLine.arguments
guard args.count >= 4 else { fail("usage: applike squares <poses> <labels.tsv> <per view> <out> [mirrored] | applike measure <squares> <looks>") }

struct LookSquare: Codable {
    var index: Int              // which picture of the clip, counted from 0
    var t: Double               // its time
    var square: [Double]        // middle x, middle y, side, angle
}

struct ClipSquares: Codable {
    var id: Int
    var view: String
    var fps: Double
    var flipped: Bool           // read as left-handed, so shown to the model flipped
    var address: Double
    var top: Double
    var impact: Double
    var asked: Int              // pictures the app would ask for
    var looks: [LookSquare]
}

struct Look: Codable {
    var square: [Double]        // in the picture's own pixels
    var landmarks: [Float]
    var world: [Float]
    var sure: Float
}

struct LookPair: Codable {
    var index: Int
    var first: Look?
    var second: Look?
}

struct ClipLooks: Codable {
    var id: Int
    var scale: Double           // picture pixels for one unit of the squares file
    var looks: [LookPair]
}

// MARK: - squares

struct Dump: Decodable {
    var id: Int
    var fps: Double
    var frames: Int
    var aspect: Double
    var t: [Int]
    var p: [[Int]]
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

func mirrored(_ joints: [String: JointPoint]) -> [String: JointPoint] {
    var out: [String: JointPoint] = [:]
    for (name, p) in joints {
        let other = name.hasPrefix("left") ? "right" + name.dropFirst(4)
            : name.hasPrefix("right") ? "left" + name.dropFirst(5) : name
        out[other] = JointPoint(x: 1 - p.x, y: p.y, c: p.c)
    }
    return out
}

func squares() throws {
    guard args.count >= 6 else { fail("squares needs: <poses> <labels.tsv> <per view> <out> [mirrored]") }
    let poses = args[2], perView = Int(args[4]) ?? 0, out = args[5]
    let flipPictures = args.count > 6 && args[6] == "mirrored"
    try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

    // The same clips measure.py reads: down the line, spread evenly through the set. (Face-on
    // the app shows no 3D number, so those are left out.)
    var ids: [Int] = []
    for line in try String(contentsOfFile: args[3], encoding: .utf8).split(separator: "\n").dropFirst() {
        let cells = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard cells.count >= 7, let id = Int(cells[0]), cells[1] == "down-the-line",
              FileManager.default.fileExists(atPath: "\(poses)/\(id).json") else { continue }
        ids.append(id)
    }
    if perView > 0, ids.count > perView {
        ids = (0..<perView).map { ids[$0 * ids.count / perView] }
    }

    var written = 0, noSwing = 0
    for id in ids {
        guard let data = FileManager.default.contents(atPath: "\(poses)/\(id).json"),
              let dump = try? JSONDecoder().decode(Dump.self, from: data), dump.fps > 0 else { continue }
        var frames: [PoseFrame] = []
        if let times = dump.ct, let others = dump.o, times.count == others.count {
            var chosen: [Int: [Int]] = [:]
            for (i, row) in dump.p.enumerated() where i < dump.t.count { chosen[dump.t[i]] = row }
            var crowd: [CrowdFrame] = []
            for (i, stamp) in times.enumerated() {
                let rows: [[Int]] = (chosen[stamp].map { [$0] } ?? []) + others[i]
                var bodies = rows.map(unpack).filter { !$0.isEmpty }
                if flipPictures { bodies = bodies.map(mirrored) }
                crowd.append(CrowdFrame(t: Double(stamp) / 100000, bodies: bodies))
            }
            frames = PersonPicker.pick(crowd, aspect: dump.aspect)
        } else {
            for (i, row) in dump.p.enumerated() where i < dump.t.count && row.count == Joint.allCases.count * 3 {
                let joints = unpack(row)
                frames.append(PoseFrame(t: Double(dump.t[i]) / 100000, joints: flipPictures ? mirrored(joints) : joints))
            }
        }
        let track = PoseTrack(aspect: dump.aspect, frames: frames)
        let metrics = SwingAnalyzer(track: track, leftHanded: false, faceOn: false).analyze()
        guard let a = metrics.addressTime, let t = metrics.topTime, let i = metrics.impactTime else {
            noSwing += 1
            continue
        }
        // As Body3DSheet does: the hand the swing reads as, and the same moments.
        let lefty = metrics.detectedLeftHanded ?? false
        let duration = Double(dump.frames) / dump.fps
        let times = Pose3DTrack.sampleTimes(address: a, top: t, impact: i).filter { $0 >= 0 && $0 <= duration - 0.02 }
        var looks: [LookSquare] = []
        var seen = Set<Int>()
        for time in times {
            // The picture on show at that moment.
            let index = Int((time * dump.fps + 1e-6).rounded(.down))
            guard index >= 0, index < dump.frames, seen.insert(index).inserted else { continue }
            let at = Double(index) / dump.fps
            guard let joints = track.frame(nearest: at)?.joints,
                  let square = BodyModelMaths.square(around: joints, width: dump.aspect * 1000, height: 1000) else { continue }
            looks.append(LookSquare(index: index, t: at, square: [square.cx, square.cy, square.size, square.angle]))
        }
        let clip = ClipSquares(id: id, view: "down-the-line", fps: dump.fps, flipped: lefty, address: a, top: t, impact: i,
                               asked: seen.count, looks: looks)
        try JSONEncoder().encode(clip).write(to: URL(fileURLWithPath: "\(out)/\(id).json"))
        written += 1
    }
    print("squares for \(written) clips (\(noSwing) with no swing found)\(flipPictures ? ", mirrored" : "")")
}

// MARK: - measure

func measure() throws {
    let squaresFolder = args[2], looksFolder = args[3]
    let names = ["id", "view", "found", "addressBend", "topPelvis", "topChest", "topDifference", "topBend", "topSide",
                 "impactPelvis", "impactChest", "impactDifference", "impactBend", "impactSide", "jitter", "flipped",
                 "topPelvisSteady", "topChestSteady", "oneBlock", "beyond",
                 // Cheaper ways of running the model, to see what each would cost the reading:
                 // one look at each picture instead of two, and every other picture.
                 "oneLookPelvis", "oneLookChest", "oneLookDoubt", "thinPelvis", "thinChest", "thinDoubt",
                 "bothPelvis", "bothChest", "bothDoubt", "squareRatio", "squareShift",
                 // And one that costs nothing more: the two looks averaged, instead of the
                 // second taken alone.
                 "meanPelvis", "meanChest", "meanDoubt"]
    print("ROWBM\t" + names.joined(separator: "\t"))
    let files = try FileManager.default.contentsOfDirectory(atPath: squaresFolder).filter { $0.hasSuffix(".json") }
    var secondSquares = 0, worstMiddle = 0.0, worstAngle = 0.0, oneLook = 0, pictures = 0
    for name in files.sorted(by: { (Int($0.dropLast(5)) ?? 0) < (Int($1.dropLast(5)) ?? 0) }) {
        guard let data = FileManager.default.contents(atPath: squaresFolder + "/" + name),
              let clip = try? JSONDecoder().decode(ClipSquares.self, from: data) else { continue }
        var row: [String: String] = ["id": String(clip.id), "view": clip.view, "flipped": clip.flipped ? "1" : "0"]
        var frames: [Pose3DFrame] = []
        var firstFrames: [Pose3DFrame] = []         // from the first look alone
        var meanFrames: [Pose3DFrame] = []          // from both looks, averaged
        var ratios: [Double] = [], shifts: [Double] = []
        if let data = FileManager.default.contents(atPath: looksFolder + "/" + name),
           let said = try? JSONDecoder().decode(ClipLooks.self, from: data) {
            var pairs: [Int: LookPair] = [:]
            for pair in said.looks { pairs[pair.index] = pair }
            for look in clip.looks {
                guard look.square.count == 4, let pair = pairs[look.index], let first = pair.first, first.sure > 0.5 else { continue }
                let square = BodyModelMaths.Square(cx: look.square[0] * said.scale, cy: look.square[1] * said.scale,
                                                   size: look.square[2] * said.scale, angle: look.square[3])
                guard let rough = BodyModelMaths.read(landmarks: first.landmarks, world: first.world, in: square, flipped: clip.flipped)
                else { continue }
                var best = rough
                pictures += 1
                let alone = BodyModelMaths.joints(rough.world)
                if alone.count >= 10 { firstFrames.append(Pose3DFrame(t: look.t, joints: alone)) }
                if let own = rough.next, let second = pair.second, second.square.count == 4 {
                    // How far the model's own square is from the one the 2D tracking gave.
                    ratios.append(own.size / square.size)
                    let dx: Double = own.cx - square.cx, dy: Double = own.cy - square.cy
                    shifts.append((dx * dx + dy * dy).squareRoot() / square.size)
                    // applike.py worked the second square out with its own copy of these
                    // sums: the two must agree, or it looked somewhere the app would not.
                    secondSquares += 1
                    worstMiddle = max(worstMiddle, abs(own.cx - second.square[0]), abs(own.cy - second.square[1]),
                                      abs(own.size - second.square[2]))
                    var turned = abs(own.angle - second.square[3])
                    if turned > Double.pi { turned = abs(turned - 2 * Double.pi) }
                    worstAngle = max(worstAngle, turned)
                    if second.sure > 0.5,
                       let again = BodyModelMaths.read(landmarks: second.landmarks, world: second.world, in: own, flipped: clip.flipped) {
                        best = again
                    } else {
                        oneLook += 1
                    }
                } else {
                    oneLook += 1
                }
                let made = BodyModelMaths.joints(best.world)
                if made.count >= 10 { frames.append(Pose3DFrame(t: look.t, joints: made)) }
                // Both looks averaged, point by point; where there was only one, that one.
                var middle: [[Double]] = best.world
                if best.world.count == rough.world.count {
                    for k in middle.indices where middle[k].count == 3 && rough.world[k].count == 3 {
                        for axis in 0..<3 { middle[k][axis] = (best.world[k][axis] + rough.world[k][axis]) / 2 }
                    }
                }
                let averaged = BodyModelMaths.joints(middle)
                if averaged.count >= 10 { meanFrames.append(Pose3DFrame(t: look.t, joints: averaged)) }
            }
        }
        let track = Pose3DTrack(frames: BodyModelMaths.steadied(frames), model: Pose3DTrack.secondModel)
        row["found"] = "\(track.frames.count) of \(clip.asked)"
        // Only a model that starts at address is kept by the app (Body3DSheet.fits).
        if let first = track.frames.first, first.t - clip.address < 0.12, let topIndex = track.index(nearest: clip.top) {
            let sign = Kinematics.turnSign(track, topIndex: topIndex)
            func put(_ key: String, _ value: Double?) {
                if let value { row[key] = String(format: "%.1f", value) }
            }
            put("addressBend", Kinematics.angles(track, at: 0, sign: sign).chestBend)
            let top = Kinematics.angles(track, at: topIndex, sign: sign)
            put("topPelvis", top.pelvisTurn)
            put("topChest", top.chestTurn)
            put("topDifference", top.xFactor)
            put("topBend", top.chestBend)
            put("topSide", top.sideBend.map { abs($0) })
            // What the 3D screen shows: the turn taken from the whole backswing.
            let steady = Kinematics.topTurn(track, topTime: clip.top, impactTime: clip.impact, sign: sign)
            put("topPelvisSteady", steady.pelvis)
            put("topChestSteady", steady.chest)
            row["oneBlock"] = steady.doubt == .oneBlock ? "1" : "0"
            row["beyond"] = steady.doubt == .beyondABody ? "1" : "0"
            func cheaper(_ key: String, _ pictures: [Pose3DFrame]) {
                let made = Pose3DTrack(frames: BodyModelMaths.steadied(pictures), model: Pose3DTrack.secondModel)
                guard let index = made.index(nearest: clip.top) else { return }
                let turn = Kinematics.topTurn(made, topTime: clip.top, impactTime: clip.impact,
                                              sign: Kinematics.turnSign(made, topIndex: index))
                put(key + "Pelvis", turn.pelvis)
                put(key + "Chest", turn.chest)
                row[key + "Doubt"] = turn.doubt == .oneBlock ? "block" : turn.doubt == .beyondABody ? "beyond" : "none"
            }
            func everyOther(_ pictures: [Pose3DFrame]) -> [Pose3DFrame] {
                pictures.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element }
            }
            cheaper("oneLook", firstFrames)
            cheaper("thin", everyOther(frames))
            cheaper("both", everyOther(firstFrames))
            cheaper("mean", meanFrames)
            if !ratios.isEmpty {
                row["squareRatio"] = String(format: "%.3f", ratios.sorted()[ratios.count / 2])
                row["squareShift"] = String(format: "%.3f", shifts.sorted()[shifts.count / 2])
            }
            if let last = track.frames.last, last.t >= clip.impact - 0.02, let impactIndex = track.index(nearest: clip.impact) {
                let impact = Kinematics.angles(track, at: impactIndex, sign: sign)
                put("impactPelvis", impact.pelvisTurn)
                put("impactChest", impact.chestTurn)
                put("impactDifference", impact.xFactor)
                put("impactBend", impact.chestBend)
                put("impactSide", impact.sideBend.map { abs($0) })
            }
            // How much the chest turn jumps about from one picture to the next.
            let series = track.turns("leftShoulder", "rightShoulder").compactMap { $0 }
            if series.count >= 3 {
                var jumps: [Double] = []
                for k in 1..<(series.count - 1) {
                    let bend: Double = series[k + 1] - 2 * series[k] + series[k - 1]
                    jumps.append(abs(bend))
                }
                jumps.sort()
                put("jitter", jumps[jumps.count / 2])
            }
        }
        print("ROWBM\t" + names.map { row[$0] ?? "" }.joined(separator: "\t"))
        // The whole run of turns, picture by picture (time since address, chest, pelvis), so
        // other ways of taking "the turn at the top" from it can be tried without the clips.
        let chestRun = track.turns("leftShoulder", "rightShoulder"), pelvisRun = track.turns("leftHip", "rightHip")
        var run: [String] = []
        for k in track.frames.indices {
            guard let chest = chestRun[k], let pelvis = pelvisRun[k] else { continue }
            run.append(String(format: "%.3f:%.1f:%.1f", track.frames[k].t - clip.address, chest, pelvis))
        }
        print(String(format: "ROWTURN\t%d\t%.3f\t%.3f\t", clip.id, clip.top - clip.address, clip.impact - clip.address)
              + run.joined(separator: " "))
    }
    print(String(format: "APP'S WAY: %d pictures read, %d with one look only; second square against the app's own sums in %d: at most %.4f pixels and %.5f radians apart",
                 pictures, oneLook, secondSquares, worstMiddle, worstAngle))
    if worstMiddle > 0.05 || worstAngle > 0.001 {
        fail("applike.py's second square is not the app's: its copy of the sums has drifted from BodyModelMaths")
    }
}

do {
    switch args[1] {
    case "squares": try squares()
    case "measure": try measure()
    default: fail("unknown mode \(args[1])")
    }
} catch {
    fail("\(error)")
}
