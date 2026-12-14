import SwiftUI
import Charts

/// A rotatable 3D stick figure of the swing, with the positions table and kinematic sequence
/// that 3D motion-capture apps report.
struct Body3DSheet: View {
    @Bindable var swing: Swing
    @Environment(\.dismiss) private var dismiss

    @State private var track: Pose3DTrack?
    @State private var progress = 0.0
    @State private var working = false
    @State private var failed = false
    @State private var index = 0.0
    @State private var yaw = 0.0          // degrees
    @State private var pitch = 0.0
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
    }

    private func load() async {
        if let data = swing.pose3DData, let saved = try? JSONDecoder().decode(Pose3DTrack.self, from: data),
           !saved.frames.isEmpty {
            track = saved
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
            track = result
        } else {
            if let result { Diagnostics.note("3D body view: stopped short, \(result.frames.count) pictures read") }
            failed = true
        }
    }

    // MARK: Viewer

    private func viewer(_ track: Pose3DTrack) -> some View {
        let last = Double(max(1, track.frames.count - 1))
        let i = min(track.frames.count - 1, max(0, Int(index.rounded())))
        let m = swing.metrics
        let topIndex = m?.topTime.flatMap { track.index(nearest: $0) }
        let impactIndex = m?.impactTime.flatMap { track.index(nearest: $0) }
        let sign = Kinematics.turnSign(track, topIndex: topIndex)
        let now = Kinematics.angles(track, at: i, sign: sign)
        let address = Kinematics.angles(track, at: 0, sign: sign)
        let top = topIndex.map { Kinematics.angles(track, at: $0, sign: sign) }
        let impact = impactIndex.map { Kinematics.angles(track, at: $0, sign: sign) }
        let sequence: KinematicSequence? = {
            guard let t = m?.topTime, let imp = m?.impactTime else { return nil }
            return Kinematics.sequence(track, topTime: t, impactTime: imp)
        }()

        return VStack(alignment: .leading, spacing: 14) {
            Canvas { context, size in
                draw(&context, frame: track.frames[i], size: size)
            }
            .frame(height: 320)
            .background(Color.black, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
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

            HStack(spacing: 6) {
                Button("Front") { yaw = 0; pitch = 0 }
                Button("Side") { yaw = 90; pitch = 0 }
                Button("Above") { yaw = 0; pitch = 90 }
                Spacer()
                Button("Address") { index = 0 }
                if let topIndex { Button("Top") { index = Double(topIndex) } }
                if let impactIndex { Button("Impact") { index = Double(impactIndex) } }
            }
            .buttonStyle(ChipButtonStyle())

            Slider(value: $index, in: 0...last, step: 1)

            HStack {
                tile("Pelvis turn now", now.pelvisTurn)
                tile("Chest turn now", now.chestTurn)
            }

            positionsTable(address: address, top: top, impact: impact)

            if let sequence {
                sequenceSection(sequence)
            }

            Text("Drag the figure to rotate it. Turn is measured from address: positive is away from the target, negative is open toward it. These are estimates from one camera, so compare your own swings rather than trusting the absolute numbers.")
                .font(.caption2).foregroundStyle(Theme.secondaryText)
        }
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

    private func project(_ p: [Float], size: CGSize) -> CGPoint {
        let yawR = yaw * .pi / 180
        let pitchR = pitch * .pi / 180
        let x = Double(p[0]), y = Double(p[1]), z = Double(p[2])
        let x1 = x * cos(yawR) + z * sin(yawR)
        let z1 = -x * sin(yawR) + z * cos(yawR)
        let y1 = y * cos(pitchR) - z1 * sin(pitchR)
        let scale = min(size.width, size.height) / 2.2
        return CGPoint(x: size.width / 2 + x1 * scale, y: size.height / 2 - y1 * scale)
    }

    private func draw(_ context: inout GraphicsContext, frame: Pose3DFrame, size: CGSize) {
        func line(_ a: String, _ b: String, _ color: Color, _ width: CGFloat) {
            guard let p = frame.joints[a], let q = frame.joints[b], p.count == 3, q.count == 3 else { return }
            var path = Path()
            path.move(to: project(p, size: size))
            path.addLine(to: project(q, size: size))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        for (a, b) in Pose3DExtractor.bones {
            line(a, b, .green, 3)
        }
        line("leftHip", "rightHip", .orange, 5)
        line("leftShoulder", "rightShoulder", .cyan, 5)
        for (_, p) in frame.joints where p.count == 3 {
            let v = project(p, size: size)
            context.fill(Path(ellipseIn: CGRect(x: v.x - 3, y: v.y - 3, width: 6, height: 6)), with: .color(.white))
        }
    }
}
