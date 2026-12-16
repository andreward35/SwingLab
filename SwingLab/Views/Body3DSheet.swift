import SwiftUI
import Charts

/// The swing in 3D beside its video: a figure that can be turned round, moving with the clip
/// under one slider, with the body's turn and bend at that moment, the positions table and the
/// kinematic sequence that 3D motion-capture apps report.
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

    private func load() async {
        if let data = swing.pose3DData, let saved = try? JSONDecoder().decode(Pose3DTrack.self, from: data),
           !saved.frames.isEmpty {
            show(saved)
            return
        }
        guard let m = swing.metrics, let a = m.addressTime, let t = m.topTime, let i = m.impactTime else {
            failed = true
            return
        }
        working = true
        let url = swing.videoURL
        let times = Pose3DExtractor.sampleTimes(address: a, top: t, impact: i)
        ScreenAwake.hold()
        defer { ScreenAwake.release() }
        // Closing the sheet stops the work instead of leaving it running unseen.
        let job = Task.detached(priority: .userInitiated) {
            try await Pose3DExtractor.extract(url: url, times: times) { p in
                Task { @MainActor in self.progress = p }
            }
        }
        let result = await withTaskCancellationHandler {
            try? await job.value
        } onCancel: {
            job.cancel()
        }
        working = false
        guard !Task.isCancelled, swing.modelContext != nil, !swing.isDeleted else { return }
        // Kept only if it reaches impact: half a model would show the wrong position as "Impact".
        if let result, let last = result.frames.last?.t, last >= i - 0.02 {
            swing.pose3DData = try? JSONEncoder().encode(result)
            show(result)
        } else {
            if let result { Diagnostics.note("3D body view: stopped short, \(result.frames.count) pictures read") }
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
        if player.currentTime < first || player.currentTime >= last - 0.03 { player.seek(to: first) }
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
        let sequence: KinematicSequence? = {
            guard let t = m?.topTime, let imp = m?.impactTime else { return nil }
            return Kinematics.sequence(track, topTime: t, impactTime: imp)
        }()
        let pose = track.frame(at: now) ?? track.frames[0]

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
                    Button("Quarter turn") { yaw = 90; pitch = 8 }
                    Button("From above") { yaw = 0; pitch = 90 }
                }
                .buttonStyle(ChipButtonStyle())
            }

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    tile("Pelvis turn", live.pelvisTurn)
                    tile("Chest turn", live.chestTurn)
                }
                HStack(spacing: 10) {
                    tile("Forward bend", live.chestBend)
                    tile("Side bend", live.sideBend)
                }
            }

            positionsTable(address: address, top: top, impact: impact)

            if let sequence {
                sequenceSection(sequence)
            }

            Text("Drag the figure to turn it. The numbers are for the moment the slider is on. Turn is measured from address: positive is away from the target, negative is open toward it. These are estimates from one camera, and turn is the least sure of them, so compare your own swings with each other, not with a number you read elsewhere.")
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

    private func positionsTable(address: BodyAngles, top: BodyAngles?, impact: BodyAngles?) -> some View {
        func cell(_ v: Double?) -> String { v.map { String(format: "%.0f°", $0) } ?? "–" }
        let rows: [(String, Double?, Double?, Double?)] = [
            ("Pelvis turn", address.pelvisTurn, top?.pelvisTurn, impact?.pelvisTurn),
            ("Chest turn", address.chestTurn, top?.chestTurn, impact?.chestTurn),
            ("Chest minus pelvis", address.xFactor, top?.xFactor, impact?.xFactor),
            ("Forward bend", address.chestBend, top?.chestBend, impact?.chestBend),
            ("Side bend", address.sideBend, top?.sideBend, impact?.sideBend)
        ]
        return VStack(alignment: .leading, spacing: 10) {
            Text("Positions").eyebrow()
            Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("").gridColumnAlignment(.leading)
                    Text("Address").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text("Top").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text("Impact").font(.caption).foregroundStyle(Theme.secondaryText)
                }
                ForEach(rows, id: \.0) { row in
                    GridRow {
                        Text(row.0).font(.subheadline)
                        Text(cell(row.1)).font(.subheadline.monospacedDigit())
                        Text(cell(row.2)).font(.subheadline.monospacedDigit())
                        Text(cell(row.3)).font(.subheadline.monospacedDigit())
                    }
                }
            }
            .foregroundStyle(Theme.text)
        }
        .card()
    }

    private struct CurvePoint: Identifiable {
        let id: String
        let t: Double
        let segment: String
        let value: Double
    }

    private func sequenceSection(_ s: KinematicSequence) -> some View {
        let start = s.samples.first?.t ?? 0
        let points: [CurvePoint] = s.samples.flatMap { sample in
            [CurvePoint(id: "p\(sample.id)", t: sample.t - start, segment: "Pelvis", value: sample.pelvis),
             CurvePoint(id: "c\(sample.id)", t: sample.t - start, segment: "Chest", value: sample.chest),
             CurvePoint(id: "h\(sample.id)", t: sample.t - start, segment: "Hands", value: sample.hands)]
        }
        let severity: Severity = s.isProximalToDistal ? .good : .watch
        return VStack(alignment: .leading, spacing: 10) {
            Text("Kinematic sequence").eyebrow()
            HStack(spacing: 6) {
                Image(systemName: severity.symbol).foregroundStyle(severity.color)
                Text("Peak speed order: " + s.order.joined(separator: " → "))
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.text)
            }
            Chart(points) { point in
                LineMark(x: .value("Seconds from the top", point.t), y: .value("% of peak", point.value))
                    .foregroundStyle(by: .value("Segment", point.segment))
            }
            .chartXAxisLabel("Seconds from the top of the backswing")
            .chartYAxisLabel("% of each segment's own peak speed")
            .frame(height: 180)
            Text(String(format: "Peaks: pelvis %.0f°/s, chest %.0f°/s, hands %.1f m/s. Efficient swings usually peak pelvis first, then chest, then hands, each later and faster than the one before.",
                        s.pelvisPeak, s.chestPeak, s.handsPeak))
                .font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .card()
    }

    private func tile(_ title: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText)
            Text(value.map { String(format: "%.0f°", $0) } ?? "–")
                .font(.title3.monospacedDigit().bold())
                .foregroundStyle(Theme.text)
        }
        .card(padding: 12)
    }

    // MARK: Drawing the figure

    /// How thick each part of the figure is, in metres, by the joint at its far end.
    private static let thickness: [String: Double] = [
        "centerHead": 0.09, "leftElbow": 0.075, "rightElbow": 0.075, "leftWrist": 0.06, "rightWrist": 0.06,
        "leftKnee": 0.11, "rightKnee": 0.11, "leftAnkle": 0.085, "rightAnkle": 0.085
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

        // The ground under the feet.
        if let left = frame.joints["leftAnkle"], let right = frame.joints["rightAnkle"], left.count == 3, right.count == 3 {
            let ground = min(left[1], right[1]) - 0.06
            var ring = Path()
            for step in 0..<48 {
                let angle = Double(step) * .pi / 24
                let spot = place([Float(0.15 + 0.62 * cos(angle)), ground, Float(0.62 * sin(angle))]).point
                if step == 0 { ring.move(to: spot) } else { ring.addLine(to: spot) }
            }
            ring.closeSubpath()
            context.fill(ring, with: .color(Theme.raised))
        }

        // Every part with how near it is, farthest first.
        var parts: [(near: Double, part: Part)] = []
        for (from, to) in Self.limbs {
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
