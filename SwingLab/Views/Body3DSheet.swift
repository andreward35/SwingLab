import SwiftUI

/// The swing in 3D beside its video: a figure that can be turned round, moving with the clip
/// under one slider. Of the numbers the 3D model gives, only those that stood up on the
/// professional swings are shown (`Kinematics.shown`).
struct Body3DSheet: View {
    @Bindable var swing: Swing
    @Environment(\.dismiss) private var dismiss

    @State private var track: Pose3DTrack?
    @State private var progress = 0.0
    @State private var working = false
    @State private var failed = false
    /// The clip, when its file is there to play. The figure follows its time.
    @State private var controller: PlayerController?
    /// Where the figure is when there is no clip to follow.
    @State private var time = 0.0
    @State private var yaw = 0.0          // degrees
    @State private var pitch = 8.0
    @State private var dragStart: (Double, Double)?

    var body: some View {
        NavigationStack {
            Group {
                if let track, !track.frames.isEmpty {
                    ScrollView { viewer(track).padding() }
                } else if working {
                    VStack(spacing: 12) {
                        ProgressView(value: progress).frame(width: 220)
                        Text("Building the 3D model…").font(.subheadline).foregroundStyle(Theme.text)
                        Text("This takes a little while the first time, then it's saved.")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                    }
                    .padding()
                } else if failed {
                    ContentUnavailableView("No 3D model",
                                           systemImage: "figure.stand",
                                           description: Text("The 3D model needs a clip where the app found the swing and can see your whole body."))
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("3D body view")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(Theme.accent)
        .task { await load() }
        .onDisappear { controller?.teardown() }
    }

    /// Whether a model starts at this swing's address and reaches its impact. Its first picture
    /// is read as "Address" and is where hip turn is counted from, so a model that starts late
    /// (no body found at address, or the swing measured again since) would mislabel both.
    nonisolated private static func fits(_ model: Pose3DTrack, address: Double, impact: Double) -> Bool {
        guard let first = model.frames.first?.t, let last = model.frames.last?.t else { return false }
        return abs(first - address) <= 0.1 && last >= impact - 0.02
    }

    private func load() async {
        let m = swing.metrics
        let canBuild = swing.hasVideo && FileManager.default.fileExists(atPath: swing.videoURL.path)
        if let data = swing.pose3DData, let saved = try? JSONDecoder().decode(Pose3DTrack.self, from: data),
           !saved.frames.isEmpty {
            // A saved model that no longer fits is built again when the clip is still there;
            // without the clip it is all there is.
            var fitsNow = true
            if let a = m?.addressTime, let i = m?.impactTime { fitsNow = Self.fits(saved, address: a, impact: i) }
            // One made by the phone's own body model is made again by the second one, which
            // sees the chest turn, when that can be done.
            let older = saved.model == nil && BodyModel3D.isAvailable && swing.decodePoseTrack() != nil
            if (fitsNow && !older) || !canBuild {
                show(saved)
                return
            }
            Diagnostics.note(fitsNow ? "3D body view: saved model is the older kind, building again"
                                     : "3D body view: saved model no longer fits the swing, building again")
        }
        guard let m, let a = m.addressTime, let t = m.topTime, let i = m.impactTime else {
            failed = true
            return
        }
        working = true
        let url = swing.videoURL
        let times = Pose3DExtractor.sampleTimes(address: a, top: t, impact: i)
        ScreenAwake.hold()
        defer { ScreenAwake.release() }
        // Closing the sheet stops the work instead of leaving it running unseen.
        // The second body model when it is there and the 2D tracking can say where the golfer
        // is; the phone's own model otherwise, and when the second one fails.
        let pose2D = BodyModel3D.isAvailable ? swing.decodePoseTrack() : nil
        let lefty = m.detectedLeftHanded ?? swing.isLeftHanded
        let job = Task.detached(priority: .userInitiated) { () async throws -> Pose3DTrack in
            if let pose2D {
                do {
                    let made = try await BodyModel3D.extract(url: url, times: times, pose: pose2D, leftHanded: lefty,
                                                             note: { Diagnostics.note($0) }) { p in
                        Task { @MainActor in self.progress = p }
                    }
                    if Self.fits(made, address: a, impact: i) { return made }
                    Diagnostics.note("3D body view: the second body model read \(made.frames.count) pictures, not the whole swing; using the phone's own")
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let reason = error as NSError
                    Diagnostics.note("3D body view: the second body model failed (\(reason.domain) \(reason.code)); using the phone's own")
                }
            }
            var own = try await Pose3DExtractor.extract(url: url, times: times) { p in
                Task { @MainActor in self.progress = p }
            }
            if pose2D != nil { own.model = Pose3DTrack.ownModelAfterSecond }
            return own
        }
        let began = Date()
        let outcome = await withTaskCancellationHandler {
            await job.result
        } onCancel: {
            job.cancel()
        }
        working = false
        guard !Task.isCancelled, swing.modelContext != nil, !swing.isDeleted else { return }
        switch outcome {
        case .success(let result):
            // Kept only if it runs from address to impact: half a model would show the wrong
            // position as "Address" or "Impact".
            if Self.fits(result, address: a, impact: i) {
                swing.pose3DData = try? JSONEncoder().encode(result)
                Diagnostics.note("3D body view: built by \(result.model == Pose3DTrack.secondModel ? "the second body model" : "the phone's own model"), \(result.frames.count) pictures in \(Int(Date().timeIntervalSince(began))) s")
                if result.model == Pose3DTrack.secondModel {
                    let sign = Kinematics.turnSign(result, topIndex: result.index(nearest: t))
                    switch Kinematics.topTurn(result, topTime: t, impactTime: i, sign: sign).doubt {
                    case .oneBlock: Diagnostics.note("3D body view: chest and hips read as one block, no turn shown")
                    case .beyondABody: Diagnostics.note("3D body view: turn read further than a body goes, no turn shown")
                    case nil: break
                    }
                }
                show(result)
            } else {
                let late = Int((((result.frames.first?.t ?? a) - a) * 1000).rounded())
                let short = Int(((i - (result.frames.last?.t ?? i)) * 1000).rounded())
                Diagnostics.note("3D body view: not kept, \(result.frames.count) pictures read, starts \(late) ms after address, ends \(short) ms before impact")
                failed = true
            }
        case .failure(let error):
            if !(error is CancellationError) {
                let reason = error as NSError
                Diagnostics.note("3D body view: could not be built (\(reason.domain) \(reason.code))")
            }
            failed = true
        }
    }

    /// Puts the figure on screen, with the clip beside it when its file is there.
    private func show(_ loaded: Pose3DTrack) {
        track = loaded
        let first = loaded.frames.first?.t ?? 0
        let last = loaded.frames.last?.t ?? first
        // Launch argument used by the automated screenshot run: -show3D top.
        let atTop = UserDefaults.standard.string(forKey: "show3D") == "top"
        let start = atTop ? (swing.metrics?.topTime ?? first) : first
        time = start
        guard controller == nil, last > first else { return }
        guard swing.hasVideo, FileManager.default.fileExists(atPath: swing.videoURL.path) else {
            Diagnostics.note("3D body view: no clip to play, figure only")
            return
        }
        let player = PlayerController(url: swing.videoURL)
        player.setRate(0.25)
        player.loopRange = first...last
        player.seek(to: start)
        controller = player
    }

    private func move(to newTime: Double) {
        if let controller {
            controller.pause()
            controller.seek(to: newTime)
        } else {
            time = newTime
        }
    }

    private func togglePlay(_ player: PlayerController, first: Double, last: Double) {
        if player.isPlaying {
            player.pause()
            return
        }
        // Where the clip really is, not where it was last asked to go: a jump asked for before
        // the clip was ready may not have happened.
        let at = player.player.currentTime().seconds
        if !at.isFinite || at < first - 0.05 || at >= last - 0.03 { player.seek(to: first) }
        player.play()
    }

    // MARK: Viewer

    private func viewer(_ track: Pose3DTrack) -> some View {
        let first = track.frames.first?.t ?? 0
        let last = max(first + 0.01, track.frames.last?.t ?? first)
        let now = min(last, max(first, controller?.currentTime ?? time))
        let m = swing.metrics
        let topIndex = m?.topTime.flatMap { track.index(nearest: $0) }
        let impactIndex = m?.impactTime.flatMap { track.index(nearest: $0) }
        let sign = Kinematics.turnSign(track, topIndex: topIndex)
        let live = Kinematics.angles(track, time: now, sign: sign)
        let address = Kinematics.angles(track, at: 0, sign: sign)
        let top = topIndex.map { Kinematics.angles(track, at: $0, sign: sign) }
        let impact = impactIndex.map { Kinematics.angles(track, at: $0, sign: sign) }
        let numbers = Kinematics.shown(faceOn: swing.isFaceOn, model: track.model)
        let second = track.model == Pose3DTrack.secondModel
        // The second model's turn at the top is taken from the whole backswing, and not
        // shown at all when chest and hips read as one block (`Kinematics.topTurn`).
        let turn: (hips: Double?, chest: Double?, doubt: Kinematics.TopTurn.Doubt?) = {
            if second, let topTime = m?.topTime {
                let steady = Kinematics.topTurn(track, topTime: topTime, impactTime: m?.impactTime, sign: sign)
                if let doubt = steady.doubt { return (nil, nil, doubt) }
                return (steady.pelvis, steady.chest, nil)
            }
            return (top?.pelvisTurn.map { abs($0) }, top?.chestTurn.map { abs($0) }, nil)
        }()
        let pose = track.frame(at: now) ?? track.frames[0]
        // Seen from behind the ball a right-hander faces one side of the picture and a
        // left-hander the other, so the quarter turn that shows the golfer's front differs.
        let lefty = m?.detectedLeftHanded ?? swing.isLeftHanded

        return VStack(alignment: .leading, spacing: 14) {
            // An upright clip stands beside the figure; a wide one sits above it.
            if let controller, controller.videoSize.height > controller.videoSize.width {
                HStack(spacing: 10) {
                    clip(controller).frame(height: 300)
                    figure(pose).frame(height: 300)
                }
            } else {
                if let controller {
                    clip(controller).frame(maxHeight: 230)
                }
                figure(pose).frame(height: 300)
            }

            HStack(spacing: 12) {
                if let controller {
                    Button { togglePlay(controller, first: first, last: last) } label: {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: 30)
                    }
                    .accessibilityLabel(controller.isPlaying ? "Pause" : "Play slowly")
                }
                Slider(value: Binding(get: { now }, set: { move(to: $0) }), in: first...last)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button("Address") { move(to: first) }
                    if let t = m?.topTime { Button("Top") { move(to: t) } }
                    if let t = m?.impactTime { Button("Impact") { move(to: t) } }
                    Divider().frame(height: 18)
                    Button("As filmed") { yaw = 0; pitch = 8 }
                    Button("Quarter turn") { yaw = lefty ? 90 : -90; pitch = 8 }
                    Button("From above") { yaw = 0; pitch = 90 }
                }
                .buttonStyle(ChipButtonStyle())
            }

            if !numbers.isEmpty {
                HStack(spacing: 10) {
                    if numbers.contains(.forwardBend) {
                        tile("Forward bend now", live.chestBend, narrow: numbers.count > 2)
                    }
                    if numbers.contains(.pelvisTurnAtTop) {
                        tile("Hip turn at the top", turn.hips, rough: true, narrow: numbers.count > 2)
                    }
                    if numbers.contains(.chestTurn) {
                        tile("Chest turn at the top", turn.chest, rough: true, narrow: numbers.count > 2)
                    }
                }
                if let doubt = turn.doubt {
                    Text(doubt == .oneBlock
                         ? "On this swing the model read the chest and hips turning almost as one, which is its known mistake, so no turn is given. The figure may be out as well."
                         : "On this swing the model read a turn further than a body goes, so no turn is given. The figure may be out as well.")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                if numbers.contains(.forwardBend) {
                    bendTable(address: address, top: top, impact: impact)
                }
            }

            Text(second
                 ? (numbers.isEmpty
                    ? "Drag the figure to turn it. The figure is an estimate of the body from one camera, made on this phone. Filmed face-on, its numbers did not hold up when checked on tour players' swings, so none are shown."
                    : "Drag the figure to turn it. The figure is an estimate of the body from one camera, made on this phone. Checked on tour players' swings, its forward bend holds up, and its hip turn and chest turn at the top sit where theirs are measured on the whole, so those are shown as \"about\": for one swing a number can be well out. It shows the hips square at impact when they are open, so no number is given there. Look for a change across several swings, not at one.")
                 : numbers.isEmpty
                 ? "Drag the figure to turn it. The figure is the phone's own estimate of the body from one camera. Filmed face-on, its numbers did not hold up when checked on tour players' swings, so none are shown."
                 : "Drag the figure to turn it. The figure is the phone's own estimate of the body from one camera. Checked on tour players' swings, its forward bend holds up and its hip turn at the top is roughly where theirs is measured, so those are shown. It shows the shoulders turning only about half as far as they really do, and the hips square at impact when they are open, so no number is given for those. Compare your own swings with each other.")
                .font(.caption2).foregroundStyle(Theme.secondaryText)
        }
    }

    private func clip(_ player: PlayerController) -> some View {
        PlayerLayerView(player: player.player)
            .aspectRatio(player.videoSize, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }

    private func figure(_ pose: Pose3DFrame) -> some View {
        Canvas { context, size in
            draw(&context, frame: pose, size: size)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .gesture(
            DragGesture()
                .onChanged { value in
                    if dragStart == nil { dragStart = (yaw, pitch) }
                    if let start = dragStart {
                        yaw = start.0 + value.translation.width * 0.5
                        pitch = max(-90, min(90, start.1 + value.translation.height * 0.5))
                    }
                }
                .onEnded { _ in dragStart = nil }
        )
        .accessibilityLabel("3D figure of the swing. Drag to turn it.")
    }

    private func bendTable(address: BodyAngles, top: BodyAngles?, impact: BodyAngles?) -> some View {
        func cell(_ v: Double?) -> String { v.map { String(format: "%.0f°", $0) } ?? "–" }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Forward bend").eyebrow()
            Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("Address").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text("Top").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text("Impact").font(.caption).foregroundStyle(Theme.secondaryText)
                }
                GridRow {
                    Text(cell(address.chestBend)).font(.subheadline.monospacedDigit())
                    Text(cell(top?.chestBend)).font(.subheadline.monospacedDigit())
                    Text(cell(impact?.chestBend)).font(.subheadline.monospacedDigit())
                }
            }
            .foregroundStyle(Theme.text)
        }
        .card()
    }

    /// `narrow`: one of three in a row, so its title may take two lines and its number shrink a
    /// little, and all three keep their numbers on one level.
    private func tile(_ title: String, _ value: Double?, rough: Bool = false, narrow: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText)
                .lineLimit(narrow ? 2 : 1, reservesSpace: narrow)
                .fixedSize(horizontal: false, vertical: true)
            Text((rough && value != nil ? "about " : "") + (value.map { String(format: "%.0f°", $0) } ?? "–"))
                .font(.title3.monospacedDigit().bold())
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .card(padding: 12)
    }

    // MARK: Drawing the figure

    /// How thick each part of the figure is, in metres, by the joint at its far end.
    private static let thickness: [String: Double] = [
        "centerHead": 0.09, "leftElbow": 0.075, "rightElbow": 0.075, "leftWrist": 0.06, "rightWrist": 0.06,
        "leftKnee": 0.11, "rightKnee": 0.11, "leftAnkle": 0.085, "rightAnkle": 0.085,
        "leftToe": 0.07, "rightToe": 0.07, "leftHand": 0.065, "rightHand": 0.065
    ]
    private static let limbs: [(String, String)] = [
        ("centerShoulder", "centerHead"),
        ("leftShoulder", "leftElbow"), ("leftElbow", "leftWrist"),
        ("rightShoulder", "rightElbow"), ("rightElbow", "rightWrist"),
        ("leftHip", "leftKnee"), ("leftKnee", "leftAnkle"),
        ("rightHip", "rightKnee"), ("rightKnee", "rightAnkle")
    ]
    private static let dots = ["leftShoulder", "rightShoulder", "leftElbow", "rightElbow", "leftWrist", "rightWrist",
                               "leftHip", "rightHip", "leftKnee", "rightKnee", "leftAnkle", "rightAnkle"]

    private enum Part {
        case limb(String, String)
        case torso
        case head
    }

    /// A jointed figure with some body to it: limbs, a filled torso and a head, the nearer
    /// parts drawn last and lighter, with a line through the hips and one through the shoulders
    /// so their turn can be read at a glance.
    private func draw(_ context: inout GraphicsContext, frame: Pose3DFrame, size: CGSize) {
        let scale: Double = Double(min(size.width, size.height)) / 2.15
        let midX: Double = Double(size.width) / 2, midY: Double = Double(size.height) / 2
        let yawR = yaw * .pi / 180
        let pitchR = pitch * .pi / 180
        /// Where a point lands on the page, and how near the viewer it is.
        func place(_ p: [Float]) -> (point: CGPoint, near: Double) {
            let x = Double(p[0]), y = Double(p[1]) + 0.08, z = Double(p[2])
            let x1 = x * cos(yawR) + z * sin(yawR)
            let z1 = -x * sin(yawR) + z * cos(yawR)
            let y1 = y * cos(pitchR) - z1 * sin(pitchR)
            let z2 = y * sin(pitchR) + z1 * cos(pitchR)
            return (CGPoint(x: midX + x1 * scale, y: midY - y1 * scale), z2)
        }
        var seen: [String: (point: CGPoint, near: Double)] = [:]
        for (name, p) in frame.joints where p.count == 3 { seen[name] = place(p) }

        // The ground under the feet: under the soles when the figure has feet, a little
        // under the ankles when it does not.
        if let left = frame.joints["leftAnkle"], let right = frame.joints["rightAnkle"], left.count == 3, right.count == 3 {
            var ground = min(left[1], right[1]) - 0.06
            let soles: [Float] = ["leftHeel", "rightHeel", "leftToe", "rightToe"].compactMap { name in
                guard let p = frame.joints[name], p.count == 3 else { return nil }
                return p[1]
            }
            if soles.count == 4, let lowest = soles.min() { ground = lowest - 0.04 }
            var ring = Path()
            for step in 0..<48 {
                let angle = Double(step) * .pi / 24
                let spot = place([Float(0.62 * cos(angle)), ground, Float(0.62 * sin(angle))]).point
                if step == 0 { ring.move(to: spot) } else { ring.addLine(to: spot) }
            }
            ring.closeSubpath()
            context.fill(ring, with: .color(Theme.raised))
        }

        // Every part with how near it is, farthest first.
        var parts: [(near: Double, part: Part)] = []
        for (from, to) in Self.limbs + Pose3DTrack.endings {
            if let a = seen[from], let b = seen[to] { parts.append((near: (a.near + b.near) / 2, part: Part.limb(from, to))) }
        }
        let corners: [(point: CGPoint, near: Double)] = ["leftShoulder", "rightShoulder", "rightHip", "leftHip"].compactMap { seen[$0] }
        if corners.count == 4 {
            let middle: Double = (corners[0].near + corners[1].near + corners[2].near + corners[3].near) / 4
            parts.append((near: middle, part: Part.torso))
        }
        if let head = seen["centerHead"] { parts.append((near: head.near, part: Part.head)) }
        parts.sort { $0.near < $1.near }
        let farthest = parts.first?.near ?? 0
        let depth = max(1e-6, (parts.last?.near ?? 0) - farthest)

        let edge = Theme.surface
        for item in parts {
            let light: Double = 0.56 + 0.40 * (item.near - farthest) / depth
            let shade = Color(white: light)
            switch item.part {
            case .limb(let from, let to):
                guard let a = seen[from], let b = seen[to] else { continue }
                let width = CGFloat((Self.thickness[to] ?? 0.07) * scale)
                var path = Path()
                path.move(to: a.point)
                path.addLine(to: b.point)
                context.stroke(path, with: .color(edge), style: StrokeStyle(lineWidth: width + 4, lineCap: .round))
                context.stroke(path, with: .color(shade), style: StrokeStyle(lineWidth: width, lineCap: .round))
            case .torso:
                let width = CGFloat(0.11 * scale)
                var path = Path()
                path.move(to: corners[0].point)
                for corner in corners.dropFirst() { path.addLine(to: corner.point) }
                path.closeSubpath()
                context.stroke(path, with: .color(edge), style: StrokeStyle(lineWidth: width + 4, lineCap: .round, lineJoin: .round))
                context.fill(path, with: .color(shade))
                context.stroke(path, with: .color(shade), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            case .head:
                guard let head = seen["centerHead"] else { continue }
                let radius = CGFloat(0.115 * scale)
                let outer = CGRect(x: head.point.x - radius - 2, y: head.point.y - radius - 2, width: radius * 2 + 4, height: radius * 2 + 4)
                context.fill(Path(ellipseIn: outer), with: .color(edge))
                context.fill(Path(ellipseIn: outer.insetBy(dx: 2, dy: 2)), with: .color(shade))
            }
        }

        // A line through the hips and one through the shoulders, carried on past the body.
        func rod(_ from: String, _ to: String, _ color: Color) {
            guard let p = frame.joints[from], let q = frame.joints[to], p.count == 3, q.count == 3 else { return }
            let a: [Float] = [p[0] + (p[0] - q[0]) * 0.9, p[1] + (p[1] - q[1]) * 0.9, p[2] + (p[2] - q[2]) * 0.9]
            let b: [Float] = [q[0] + (q[0] - p[0]) * 0.9, q[1] + (q[1] - p[1]) * 0.9, q[2] + (q[2] - p[2]) * 0.9]
            var path = Path()
            path.move(to: place(a).point)
            path.addLine(to: place(b).point)
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        rod("leftHip", "rightHip", Theme.accent)
        rod("leftShoulder", "rightShoulder", Theme.info)

        for name in Self.dots {
            guard let joint = seen[name] else { continue }
            let v = joint.point
            context.fill(Path(ellipseIn: CGRect(x: v.x - 3.2, y: v.y - 3.2, width: 6.4, height: 6.4)), with: .color(edge))
            context.fill(Path(ellipseIn: CGRect(x: v.x - 2.2, y: v.y - 2.2, width: 4.4, height: 4.4)), with: .color(Theme.accent))
        }
    }
}
