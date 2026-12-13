import SwiftUI
import SwiftData

struct SwingDetailView: View {
    @Bindable var swing: Swing

    @State private var controller: PlayerController?
    @State private var track: PoseTrack?
    @State private var club: ClubTrack?
    @State private var ball: BallTrack?
    @State private var drawings: [Drawing] = []
    @State private var loaded = false
    @State private var showSkeleton = true
    @State private var showReference = true
    @State private var showHandPath = true
    @State private var showClub = true
    @State private var tool: DrawTool = .none
    @State private var showSequence = false
    @State private var show3D = false
    @State private var recorder = LessonRecorder()
    @State private var showLessonShare = false
    @State private var working: String?
    @State private var notice: String?
    @State private var importer = SwingImporter()
    @State private var showAccess = false
    @Environment(\.modelContext) private var context

    var body: some View {
        let metrics = swing.metrics

        GeometryReader { geo in
            VStack(spacing: 0) {
                if let controller {
                    VideoStage(controller: controller, track: track, metrics: metrics,
                               leftHanded: metrics?.detectedLeftHanded ?? swing.isLeftHanded,
                               showSkeleton: showSkeleton, showReference: showReference,
                               showHandPath: showHandPath,
                               club: club, ball: ball, showClub: showClub, faceOn: swing.isFaceOn,
                               drawings: $drawings, tool: tool)
                        .frame(height: geo.size.height * 0.52)
                        .overlay(alignment: .bottom) {
                            if let working {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(working).font(.caption.bold())
                                }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.regularMaterial, in: Capsule())
                                .padding(8)
                            }
                        }
                    TransportBar(controller: controller, metrics: metrics)
                } else {
                    Color.black.frame(height: geo.size.height * 0.52)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        overlayControls
                        if let metrics {
                            FindingsList(findings: metrics.findings)
                            MetricsGrid(metrics: metrics)
                        } else {
                            unmeasuredCard
                        }
                        details
                    }
                    .padding()
                }
            }
        }
        .navigationTitle(swing.club)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if recorder.isRecording {
                    Button { recorder.stop() } label: {
                        Label("Stop", systemImage: "stop.circle.fill").foregroundStyle(.red)
                    }
                } else {
                    Menu {
                        Button { show3D = true } label: {
                            Label("3D body view", systemImage: "rotate.3d")
                        }
                        Button { trackClub() } label: {
                            Label("Track club (experimental)", systemImage: "line.diagonal")
                        }
                        .disabled(working != nil || swing.isFaceOn)
                        Button { traceBall() } label: {
                            Label("Trace ball flight (experimental)", systemImage: "scribble")
                        }
                        .disabled(working != nil)
                        Divider()
                        Button { showSequence = true } label: {
                            Label("Swing sequence image", systemImage: "rectangle.split.3x1")
                        }
                        Button { recorder.start() } label: {
                            Label("Record voice-over", systemImage: "mic.circle")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showSequence) {
            SequenceSheet(swing: swing)
        }
        .sheet(isPresented: $show3D) {
            Body3DSheet(swing: swing)
        }
        .sheet(isPresented: $showLessonShare) {
            if let url = recorder.outputURL {
                LessonShareSheet(url: url)
            }
        }
        .onChange(of: recorder.outputURL) { _, url in
            if url != nil { showLessonShare = true }
        }
        .alert("Couldn't record",
               isPresented: Binding(get: { recorder.errorMessage != nil },
                                    set: { if !$0 { recorder.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(recorder.errorMessage ?? "")
        }
        .alert("SwingLab",
               isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
        .task {
            guard !loaded else { return }
            loaded = true
            controller = PlayerController(url: swing.videoURL)
            drawings = swing.drawings
            club = swing.decodeClubTrack()
            ball = swing.decodeBallTrack()
            // Swings measured by an older version of the app get the newer measurements and drills.
            if swing.poseData != nil, swing.metrics?.version != SwingMetrics.currentVersion {
                swing.reanalyze()
            }
            let data = swing.poseData
            track = await Task.detached {
                guard let data else { return nil as PoseTrack? }
                return try? JSONDecoder().decode(PoseTrack.self, from: data)
            }.value
        }
        .onChange(of: drawings) { old, new in
            swing.drawingsData = try? JSONEncoder().encode(new)
            let oldPlane = old.first { $0.kind == .plane }
            let newPlane = new.first { $0.kind == .plane }
            if oldPlane != newPlane { swing.reanalyze() }
            // Tapping a new ball position starts a trace straight away.
            let oldBall = old.first { $0.kind == .ball }
            let newBall = new.first { $0.kind == .ball }
            if loaded, track != nil, newBall != nil, oldBall != newBall, tool == .ball { traceBall() }
        }
        .onDisappear {
            controller?.pause()
            if recorder.isRecording { recorder.stop() }
        }
    }

    /// Shown for a clip that was saved without analysis (free analyses used up, or no swing found yet).
    @ViewBuilder
    private var unmeasuredCard: some View {
        let access = AccessStore.shared
        VStack(alignment: .leading, spacing: 10) {
            Text("Not measured").font(.headline)
            if importer.isWorking {
                ProgressView(value: importer.progress)
                Text(importer.status).font(.caption).foregroundStyle(.secondary)
            } else if access.canAnalyse {
                Text(access.invited ? "This clip was saved without analysis."
                     : "This clip was saved without analysis. Measuring it uses one of your free analyses if a swing is found.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Analyse this swing") {
                    Task {
                        await importer.analyse(swing, context: context)
                        track = swing.decodePoseTrack()
                        club = swing.decodeClubTrack()
                    }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("You've used this month's free analyses. You can still replay, slow down and draw on this swing. Invited members get unlimited analyses.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Enter an invite code") { showAccess = true }
                    .buttonStyle(.borderedProminent)
            }
        }
        .sheet(isPresented: $showAccess) { AccessSheet() }
    }

    // MARK: Experimental tracking

    private func trackClub() {
        guard working == nil else { return }
        guard let track, let metrics = swing.metrics, metrics.impactTime != nil else {
            notice = "Club tracking needs a clip where the app found the swing."
            return
        }
        working = "Tracking the club…"
        let url = swing.videoURL
        Task {
            let result = try? await Task.detached(priority: .userInitiated) {
                try await ClubTracker.track(url: url, pose: track, metrics: metrics)
            }.value
            working = nil
            if let found = result {
                swing.clubData = try? JSONEncoder().encode(found)
                club = found
                showClub = true
                swing.reanalyze()
            } else {
                notice = "Couldn't find the club in this clip."
            }
        }
    }

    private func traceBall() {
        guard working == nil else { return }
        guard let impact = swing.metrics?.impactTime else {
            notice = "Ball tracing needs a clip where the app found impact."
            return
        }
        // Start from the ball you tapped, or failing that the clubhead end of your plane line.
        var start = drawings.first { $0.kind == .ball }?.points.first
        if start == nil, let plane = drawings.first(where: { $0.kind == .plane })?.points, plane.count == 2 {
            start = plane[0].y > plane[1].y ? plane[0] : plane[1]
        }
        guard let start else {
            notice = "Choose Ball in the drawing tools, jump to address and tap the ball. The trace starts from there."
            return
        }
        working = "Tracing the ball…"
        let url = swing.videoURL
        let pose = track
        let faceOn = swing.isFaceOn
        let leftHanded = swing.metrics?.detectedLeftHanded ?? swing.isLeftHanded
        Task {
            let result = try? await Task.detached(priority: .userInitiated) {
                try await BallTracer.trace(url: url, start: start, impactTime: impact, pose: pose,
                                           faceOn: faceOn, leftHanded: leftHanded)
            }.value
            working = nil
            if let result, result.points.count >= 4 {
                swing.ballData = try? JSONEncoder().encode(result)
                ball = result
            } else {
                notice = "Couldn't follow the ball in this clip. It works best on a tripod, with the ball against a darker background."
            }
        }
    }

    // MARK: Controls

    private var overlayControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Toggle("Skeleton", isOn: $showSkeleton)
                    Toggle("Guides", isOn: $showReference)
                    Toggle("Hand path", isOn: $showHandPath)
                    if club != nil { Toggle("Club", isOn: $showClub) }
                    if ball != nil {
                        Button("Clear ball trace") {
                            ball = nil
                            swing.ballData = nil
                        }
                    }
                }
                .toggleStyle(.button)
                .buttonStyle(.bordered)
            }

            HStack {
                Picker("Draw", selection: $tool) {
                    ForEach(DrawTool.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                Button { if !drawings.isEmpty { drawings.removeLast() } } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(drawings.isEmpty)
                Button(role: .destructive) { drawings.removeAll() } label: {
                    Image(systemName: "trash")
                }
                .disabled(drawings.isEmpty)
            }

            switch tool {
            case .none:
                EmptyView()
            case .line:
                Text("Drag on the video to draw a line.").font(.caption).foregroundStyle(.secondary)
            case .angle:
                Text("Tap three points: one end, the corner, the other end.").font(.caption).foregroundStyle(.secondary)
            case .plane:
                Text("Jump to Address, then drag along the club shaft from the clubhead to the grip. The app extends it and adds a second line through your shoulders.")
                    .font(.caption).foregroundStyle(.secondary)
            case .ball:
                Text("Jump to Address, then tap the ball. The app tries to trace its flight from there.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if recorder.isRecording {
                Label("Recording screen and microphone. Scrub, draw and talk, then tap Stop.", systemImage: "record.circle")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Details").font(.headline)
            Picker("Club", selection: $swing.club) {
                ForEach(Swing.clubs, id: \.self) { Text($0) }
            }
            Picker("Camera angle", selection: $swing.cameraAngle) {
                Text("Down the line").tag("dtl")
                Text("Face-on").tag("faceOn")
            }
            .pickerStyle(.segmented)
            .onChange(of: swing.cameraAngle) { _, _ in swing.reanalyze() }
            Toggle("Left-handed", isOn: $swing.isLeftHanded)
                .onChange(of: swing.isLeftHanded) { _, _ in swing.reanalyze() }
            Text("Normally detected from your backswing; the switch is a fallback.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Notes (feel, ball flight, what you were working on)", text: $swing.notes, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
        }
    }
}

struct FindingsList: View {
    let findings: [Finding]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Feedback").font(.headline)
            ForEach(findings) { finding in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon(finding.severity))
                        .foregroundStyle(color(finding.severity))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(finding.title).font(.subheadline.bold())
                        Text(finding.detail).font(.caption).foregroundStyle(.secondary)
                        if let drill = finding.drill {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "figure.golf")
                                Text(drill)
                            }
                            .font(.caption)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
    }

    private func icon(_ s: Severity) -> String {
        switch s {
        case .good: return "checkmark.circle.fill"
        case .watch: return "eye.fill"
        case .fault: return "exclamationmark.triangle.fill"
        }
    }

    private func color(_ s: Severity) -> Color {
        switch s {
        case .good: return .green
        case .watch: return .orange
        case .fault: return .red
        }
    }
}

struct MetricsGrid: View {
    let metrics: SwingMetrics

    private var rows: [(String, String)] {
        var out: [(String, String)] = []
        func add(_ name: String, _ value: Double?, _ format: String, _ unit: String) {
            if let value { out.append((name, String(format: format, value) + unit)) }
        }
        add("Tempo", metrics.tempoRatio, "%.1f", " : 1")
        if let frames = metrics.tempoFrames {
            out.append(("Tempo in 30 fps frames", "\(frames.back)/\(frames.down)"))
        }
        add("Backswing", metrics.backswingDuration, "%.2f", " s")
        add("Downswing", metrics.downswingDuration, "%.2f", " s")
        add("Spine at address", metrics.spineAngleAddress, "%.0f", "°")
        add("Spine at top", metrics.spineAngleTop, "%.0f", "°")
        add("Spine at impact", metrics.spineAngleImpact, "%.0f", "°")
        add("Hips toward ball", metrics.hipDriftPct, "%+.0f", "%")
        add("Head move to top", metrics.headMoveTopPct, "%.0f", "%")
        add("Head move to impact", metrics.headMoveImpactPct, "%.0f", "%")
        add("Head rise at impact", metrics.headRisePct, "%+.0f", "%")
        add("Hip lift at impact", metrics.hipLiftPct, "%+.0f", "%")
        add("Trail knee flex", metrics.trailKneeFlexAddress, "%.0f", "°")
        add("Downswing hand path", metrics.handPathShiftPct, "%+.0f", "%")
        add("Hands over shaft line, impact", metrics.handsAbovePlaneImpactPct, "%+.0f", "%")
        add("Hands over shoulder line, top", metrics.handsVsShoulderPlaneTopPct, "%+.0f", "%")
        add("Club steepening", metrics.shaftSteepeningDeg, "%+.0f", "°")
        add("Club found in", metrics.clubTrackQuality.map { $0 * 100 }, "%.0f", "% of frames")
        add("Sway in backswing", metrics.swayPct, "%+.0f", "%")
        add("Hip shift at impact", metrics.hipShiftImpactPct, "%+.0f", "%")
        add("Head sway to top", metrics.headSwayTopPct, "%+.0f", "%")
        add("Head shift at impact", metrics.headShiftImpactPct, "%+.0f", "%")
        add("Side tilt at impact", metrics.sideTiltImpact, "%.0f", "°")
        add("Lead arm at top", metrics.leadArmAngleTop, "%.0f", "°")
        add("Stance / shoulder width", metrics.stanceWidthRatio, "%.2f", "")
        return out
    }

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Numbers").font(.headline)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(rows, id: \.0) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.0).font(.caption).foregroundStyle(.secondary)
                            Text(row.1).font(.title3.monospacedDigit().bold())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                Text("Percentages are relative to your torso length. Downswing hand path: + means your hands come down farther from you than they went back, − means closer. The hand path and plane numbers describe your hands, not the club, so they aren't graded. Slow-motion clips stretch the seconds but not the tempo ratio.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
