import SwiftUI
import SwiftData

struct SwingDetailView: View {
    @Bindable var swing: Swing

    @State private var controller: PlayerController?
    @State private var track: PoseTrack?
    @State private var club: ClubTrack?
    @State private var ball: BallTrack?
    @State private var ballLaunch: BallLaunch?
    @State private var drawings: [Drawing] = []
    @State private var loaded = false
    // What is drawn on the video is remembered from swing to swing. The swing line and the marks
    // at address are on to start with; the skeleton is one tap away.
    @AppStorage("overlaySkeleton") private var showSkeleton = false
    @AppStorage("overlayGuides") private var showReference = true
    @AppStorage("overlayTrace") private var showTrace = true
    @AppStorage("overlayClub") private var showClub = true
    @AppStorage("overlayPlane") private var showPlane = true
    @State private var tool: DrawTool = .none
    @State private var showSequence = false
    // Launch argument used by the automated screenshot run: -showTracePicture YES.
    @State private var showTracePicture = UserDefaults.standard.bool(forKey: "showTracePicture")
    // Launch argument used by the automated screenshot run: -show3D top.
    @State private var show3D = UserDefaults.standard.string(forKey: "show3D") != nil
    @State private var recorder = LessonRecorder()
    @State private var showLessonShare = false
    @State private var linesURL: URL?
    @State private var working: String?
    @State private var notice: String?
    @State private var importer = SwingImporter()
    @State private var checkingDate = false
    @State private var showAccess = false
    // Launch argument used by the automated screenshot run: -expandCard YES.
    @State private var expanded = UserDefaults.standard.bool(forKey: "expandCard")
    @State private var recent: [SwingMetrics] = []
    @State private var baseline = PersonalBaseline()
    @AppStorage("focusArea") private var focusRaw = FocusArea.auto.rawValue
    @Environment(\.modelContext) private var context

    /// The area the big verdict is about: the golfer's choice, or for Automatic their most common
    /// recent fault. Falls back to whatever this swing has a reading for.
    private func focus(for m: SwingMetrics) -> (area: FocusArea, note: String?) {
        let lead = PracticeChoice(raw: focusRaw).lead(for: m, recent: recent.isEmpty ? [m] : recent)
        return (lead.area.row(m) != nil ? lead.area : FocusArea.mostCommonFault(in: [m]), lead.note)
    }

    var body: some View {
        let metrics = swing.metrics

        GeometryReader { geo in
            VStack(spacing: 0) {
                if let controller {
                    VideoStage(controller: controller, track: track, metrics: metrics,
                               leftHanded: metrics?.detectedLeftHanded ?? swing.isLeftHanded,
                               showSkeleton: showSkeleton, showReference: showReference,
                               showTrace: showTrace, showPlane: showPlane && !swing.isFaceOn, clubName: swing.club,
                               club: club, ball: ball, showClub: showClub, faceOn: swing.isFaceOn,
                               drawings: $drawings, tool: tool)
                        .frame(height: geo.size.height * 0.46)
                        .overlay(alignment: .bottom) {
                            if let working {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(working).font(.caption.bold())
                                }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundStyle(Theme.text)
                                .background(Theme.raised, in: Capsule())
                                .padding(8)
                            }
                        }
                    TransportBar(controller: controller, metrics: metrics, marks: metrics?.timelineMarks() ?? [])
                } else if !swing.hasVideo {
                    // "Keep swing videos" in Settings removed it; everything measured is still here.
                    VStack(spacing: 6) {
                        Image(systemName: "film").font(.title2)
                        Text("Video removed to save space").font(.subheadline.bold())
                        Text("Everything measured from it is kept.").font(.caption)
                    }
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: geo.size.height * 0.18)
                    .background(Theme.surface)
                } else {
                    Color.black.frame(height: geo.size.height * 0.46)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // For the screenshot run only: the ball's card where it can be pictured.
                        if let ballLaunch, UserDefaults.standard.bool(forKey: "ballFirst") { BallCard(launch: ballLaunch) }
                        if let metrics {
                            let lead = focus(for: metrics)
                            ScorecardCard(metrics: metrics, focus: lead.area,
                                          standing: baseline.phrase(lead.area, metrics), note: lead.note ?? metrics.pictureMovedNote,
                                          expanded: $expanded)
                            if expanded {
                                FindingsList(findings: metrics.findings)
                                MetricsGrid(metrics: metrics)
                            }
                            // No swing was found: the clip is still there to be tried again.
                            if metrics.impactTime == nil, swing.hasVideo,
                               importer.isWorking || measuredElsewhere || AccessStore.shared.canAnalyse {
                                remeasureCard
                            }
                        } else {
                            unmeasuredCard
                        }
                        if let ballLaunch, !UserDefaults.standard.bool(forKey: "ballFirst") { BallCard(launch: ballLaunch) }
                        if swing.hasVideo { overlayControls }
                        details
                    }
                    .padding(16)
                }
            }
        }
        .background(Theme.background.ignoresSafeArea())
        // The tabs make way for the video and the scorecard while a swing is open.
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(swing.club)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if recorder.isRecording {
                    Button { recorder.stop() } label: {
                        Label("Stop", systemImage: "stop.circle.fill").foregroundStyle(Theme.fault)
                    }
                } else if swing.hasVideo {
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
                        Button { showTracePicture = true } label: {
                            Label("Swing trace picture", systemImage: "scribble.variable")
                        }
                        Button { showSequence = true } label: {
                            Label("Swing sequence image", systemImage: "rectangle.split.3x1")
                        }
                        Button { exportWithLines() } label: {
                            Label("Export with body lines", systemImage: "figure.stand.line.dotted.figure.stand")
                        }
                        .disabled(working != nil)
                        Button { recorder.start() } label: {
                            Label("Record voice-over", systemImage: "mic.circle")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                } else if swing.pose3DData != nil {
                    // The video was removed but the 3D figure built from it was kept.
                    Button { show3D = true } label: {
                        Label("3D body view", systemImage: "rotate.3d")
                    }
                }
            }
        }
        .sheet(isPresented: $showSequence) {
            SequenceSheet(swing: swing)
        }
        .sheet(isPresented: $showTracePicture) {
            TraceSheet(swing: swing)
        }
        .sheet(isPresented: $show3D) {
            Body3DSheet(swing: swing)
        }
        // Measured by another screen while this one was open: its body lines are read now.
        .onChange(of: MeasuringNow.shared.isMeasuring(swing.id)) { _, busy in
            if !busy, loaded, !importer.isWorking {
                track = swing.decodePoseTrack()
                club = swing.decodeClubTrack()
            }
        }
        // The 3D view plays the clip itself; the one underneath need not keep running unseen.
        .onChange(of: show3D) { _, shown in
            if shown { controller?.pause() }
        }
        // The 3D figure is begun, quietly, the first time the clip is played, so that it is
        // there when the 3D view is asked for. Not for every swing opened: only one whose
        // video is in play (the owner's choice).
        .onChange(of: controller?.isPlaying ?? false) { _, playing in
            if playing, loaded, !show3D { Body3DBuilder.shared.start(swing, pose: track, early: true) }
        }
        .sheet(isPresented: $showLessonShare, onDismiss: {
            // The recording was only ever a copy to share; don't leave it on the phone.
            if let url = recorder.outputURL { try? FileManager.default.removeItem(at: url) }
            recorder.outputURL = nil
        }) {
            if let url = recorder.outputURL {
                LessonShareSheet(url: url)
            }
        }
        .sheet(isPresented: Binding(get: { linesURL != nil }, set: { shown in
            if !shown {
                if let url = linesURL { try? FileManager.default.removeItem(at: url) }
                linesURL = nil
            }
        })) {
            if let url = linesURL {
                LessonShareSheet(url: url, title: "Clip with body lines ready",
                                 message: "The lines are drawn into the picture and there is no sound. Your original clip is unchanged.")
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
            if swing.hasVideo { controller = PlayerController(url: swing.videoURL) }
            drawings = swing.drawings
            club = swing.decodeClubTrack()
            ball = swing.decodeBallTrack()
            ballLaunch = swing.decodeBallLaunch()
            // Swings measured by an older version of the app get the newer measurements and drills.
            if swing.poseData != nil, swing.metrics?.version != SwingMetrics.currentVersion {
                swing.reanalyze()
            }
            // The swings around this one decide the Automatic focus and "better than your usual".
            var descriptor = FetchDescriptor<Swing>(sortBy: [SortDescriptor(\Swing.date, order: .reverse)])
            descriptor.fetchLimit = 80
            let others = (try? context.fetch(descriptor)) ?? []
            let mine = swing.date
            recent = others.prefix(10).compactMap { $0.metrics }
            baseline = PersonalBaseline.make(from: others.filter { $0.date < mine }
                .prefix(PersonalBaseline.window).compactMap { $0.metrics })
            let data = swing.poseData
            track = await Task.detached {
                guard let data else { return nil as PoseTrack? }
                return try? JSONDecoder().decode(PoseTrack.self, from: data)
            }.value
        }
        .onChange(of: drawings) { old, new in
            // Opening the swing fills this in from what is saved: nothing to save or measure again.
            guard new != swing.drawings else { return }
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
            // A 3D figure still being built is the swing screen's: it stops with the screen
            // (but not for the 3D view opening over it).
            if !show3D { Body3DBuilder.shared.stop(swing.id) }
        }
    }

    /// Shown for a clip that was saved without analysis (free analyses used up, or no swing found yet).
    @ViewBuilder
    private var unmeasuredCard: some View {
        let access = AccessStore.shared
        VStack(alignment: .leading, spacing: 12) {
            Text("Not measured").font(.headline).foregroundStyle(Theme.text)
            if importer.isWorking {
                ProgressView(value: importer.progress)
                Text(importer.status).font(.caption).foregroundStyle(Theme.secondaryText)
            } else if measuredElsewhere {
                beingMeasured
            } else if !access.canAnalyse, access.awaitingOnlineCheck {
                // The phone says a new month has begun; the count starts again once that has
                // been confirmed online. Asked for here, so the golfer is not told the month's
                // analyses are used up when it is only the check that is missing.
                Text(checkingDate ? "Checking the date…"
                     : "A new month has begun. The free analyses start again once the phone has been online to confirm the date.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                Button("Check now") { checkDate() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(checkingDate)
                    .task { checkDate() }
            } else if access.canAnalyse {
                Text(access.invited ? "This clip was saved without analysis."
                     : "This clip was saved without analysis. Measuring it uses one of your free analyses if a swing is found.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                Button("Analyse this swing") {
                    Task {
                        await importer.analyse(swing, context: context)
                        track = swing.decodePoseTrack()
                        club = swing.decodeClubTrack()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Text("You've used this month's free analyses. You can still replay, slow down and draw on this swing. Invited members get unlimited analyses.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                Button("Enter an invite code") { showAccess = true }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .card()
        .sheet(isPresented: $showAccess) { AccessSheet() }
    }

    /// This swing is being measured by another screen (the one it was imported on, or this one
    /// before it was closed and opened again). It must not be started a second time.
    private var measuredElsewhere: Bool {
        !importer.isWorking && MeasuringNow.shared.isMeasuring(swing.id)
    }

    @ViewBuilder
    private var beingMeasured: some View {
        ProgressView()
        Text("Being measured…").font(.caption).foregroundStyle(Theme.secondaryText)
    }

    private func checkDate() {
        guard !checkingDate else { return }
        checkingDate = true
        Task {
            await AccessStore.shared.checkDateOnline()
            checkingDate = false
        }
    }

    /// For a clip no swing was found in. Measuring reads the video again from the start, which
    /// is worth another go after an update of the app or when the first try was cut short.
    private var remeasureCard: some View {
        let access = AccessStore.shared
        return VStack(alignment: .leading, spacing: 12) {
            if importer.isWorking {
                ProgressView(value: importer.progress)
                Text(importer.status).font(.caption).foregroundStyle(Theme.secondaryText)
            } else if measuredElsewhere {
                beingMeasured
            } else if access.canAnalyse {
                Text(access.invited ? "No full swing was found in this clip. It can be measured again from the video."
                     : "No full swing was found in this clip. It can be measured again from the video; that uses one of your free analyses only if a swing is found.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                Button("Measure again") {
                    Task {
                        await importer.analyse(swing, context: context)
                        track = swing.decodePoseTrack()
                        club = swing.decodeClubTrack()
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .card()
    }

    // MARK: Export

    /// Makes a copy of the clip with the body lines drawn into the picture and offers to share it.
    private func exportWithLines() {
        guard working == nil else { return }
        guard let track, !track.frames.isEmpty else {
            notice = "This clip has no body tracking to draw."
            return
        }
        working = "Drawing body lines…"
        let url = swing.videoURL
        Task {
            ScreenAwake.hold()
            defer { ScreenAwake.release() }
            do {
                let made = try await Task.detached(priority: .userInitiated) {
                    try await OverlayExport.make(url: url, track: track) { _ in }
                }.value
                working = nil
                Diagnostics.note("Export with body lines: \(made.frames) frames, \(made.width)x\(made.height)")
                linesURL = made.url
            } catch {
                working = nil
                Diagnostics.note("Export with body lines failed: \(error.localizedDescription)")
                notice = "Couldn't make the clip. \(error.localizedDescription)"
            }
        }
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
            ScreenAwake.hold()
            defer { ScreenAwake.release() }
            let result = try? await Task.detached(priority: .userInitiated) {
                try await ClubTracker.track(url: url, pose: track, metrics: metrics)
            }.value
            working = nil
            // The swing may have been deleted while its clip was being read.
            guard swing.modelContext != nil, !swing.isDeleted else { return }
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
        // The ball you tapped, or failing that the clubhead end of your plane line. Without
        // either the app looks for the ball itself.
        var start = drawings.first { $0.kind == .ball }?.points.first
        if start == nil, let plane = drawings.first(where: { $0.kind == .plane })?.points, plane.count == 2 {
            start = plane[0].y > plane[1].y ? plane[0] : plane[1]
        }
        working = "Looking for the ball…"
        let url = swing.videoURL
        let pose = track
        let faceOn = swing.isFaceOn
        let leftHanded = swing.metrics?.detectedLeftHanded ?? swing.isLeftHanded
        let camera = swing.ballCamera
        Task {
            ScreenAwake.hold()
            defer { ScreenAwake.release() }
            let began = Date()
            // First the measuring kind: every picture the clip has, round impact.
            var outcome: BallMeasure.Outcome?
            if let pose {
                outcome = try? await Task.detached(priority: .userInitiated) {
                    try await BallMeasure.measure(url: url, impactTime: impact, pose: pose, faceOn: faceOn,
                                                  camera: camera, near: start)
                }.value
            }
            Diagnostics.note(String(format: "Ball, asked for on the swing's screen: %@, took %.1f s",
                                    outcome?.note ?? "the clip could not be read", Date().timeIntervalSince(began)))
            guard swing.modelContext != nil, !swing.isDeleted else {
                working = nil
                return
            }
            if let found = outcome?.measured {
                working = nil
                swing.ballData = try? JSONEncoder().encode(found)
                ball = BallTrack(points: found.points)
                ballLaunch = found.launch
                return
            }
            // Failing that, the older way: follow whatever leaves the tapped spot, to draw
            // its path. It measures nothing.
            guard let start else {
                working = nil
                notice = "Couldn't find the ball in this clip. Choose Ball in the drawing tools, jump to address and tap the ball, and the app will look from there."
                return
            }
            let result = try? await Task.detached(priority: .userInitiated) {
                try await BallTracer.trace(url: url, start: start, impactTime: impact, pose: pose,
                                           faceOn: faceOn, leftHanded: leftHanded)
            }.value
            working = nil
            guard swing.modelContext != nil, !swing.isDeleted else { return }
            if let result, result.points.count >= 4 {
                swing.ballData = try? JSONEncoder().encode(result)
                ball = result
                ballLaunch = nil
            } else {
                notice = "Couldn't follow the ball in this clip. It works best on a tripod, with the ball against a darker background."
            }
        }
    }

    // MARK: Controls

    /// What the dotted plane line is, how far to trust it, and how coaches read it.
    private var planeNote: String {
        let start = SwingTrace.markedBall(in: drawings) != nil
            ? "The plane line runs from the spot you marked up through your elbows at address."
            : "The plane line runs from the ball up through your elbows at address. The ball's spot is worked out from how you stand, so it is approximate: to set it exactly, pick Plane under Draw and drag along your club."
        return start + " Coaches call a downswing that comes down outside it, toward the ball, over the top. The swing line follows your hands, a rough guide to the club; Hand path on the scorecard measures the same move."
    }

    private var overlayControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("On the video").eyebrow()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Toggle("Trace", isOn: $showTrace)
                    if !swing.isFaceOn { Toggle("Plane", isOn: $showPlane) }
                    Toggle("Marks", isOn: $showReference)
                    Toggle("Skeleton", isOn: $showSkeleton)
                    if club != nil { Toggle("Club", isOn: $showClub) }
                    if ball != nil {
                        Button("Clear ball trace") {
                            ball = nil
                            ballLaunch = nil
                            swing.ballData = nil
                        }
                        .buttonStyle(ChipButtonStyle())
                    } else if swing.metrics?.impactTime != nil, track != nil {
                        Button("Find the ball") { traceBall() }
                            .buttonStyle(ChipButtonStyle())
                    }
                }
                .toggleStyle(ChipToggleStyle())
            }

            if showPlane, !swing.isFaceOn, swing.metrics?.impactTime != nil {
                Text(planeNote).font(.caption).foregroundStyle(Theme.secondaryText)
            }

            HStack(spacing: 12) {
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
                Text("Drag on the video to draw a line.").font(.caption).foregroundStyle(Theme.secondaryText)
            case .angle:
                Text("Tap three points: one end, the corner, the other end.").font(.caption).foregroundStyle(Theme.secondaryText)
            case .plane:
                Text("Jump to Address, then drag along the club shaft from the clubhead to the grip. The app extends it, and the dotted plane line then starts exactly at your clubhead.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            case .ball:
                Text("Jump to Address, then tap the ball. The app tries to trace its flight from there.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }

            if recorder.isRecording {
                Label("Recording screen and microphone. Scrub, draw and talk, then tap Stop.", systemImage: "record.circle")
                    .font(.caption).foregroundStyle(Theme.fault)
            }
        }
        .card()
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Details").eyebrow()
            MenuRow(title: "Club", value: swing.club) {
                Picker("Club", selection: $swing.club) {
                    ForEach(Swing.clubs, id: \.self) { Text($0) }
                }
            }
            Picker("Camera angle", selection: $swing.cameraAngle) {
                Text("Down the line").tag("dtl")
                Text("Face-on").tag("faceOn")
            }
            .pickerStyle(.segmented)
            .onChange(of: swing.cameraAngle) { _, _ in swing.reanalyze() }
            Toggle("Left-handed", isOn: $swing.isLeftHanded)
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .onChange(of: swing.isLeftHanded) { _, _ in swing.reanalyze() }
            Text("Normally detected from your backswing; the switch is a fallback.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
            TextField("Notes (feel, ball flight, what you were working on)", text: $swing.notes, axis: .vertical)
                .lineLimit(3...8)
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .padding(10)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .card()
    }
}

struct FindingsList: View {
    let findings: [Finding]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Feedback").eyebrow()
            ForEach(findings) { finding in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: finding.severity.symbol)
                        .foregroundStyle(finding.severity.color)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(finding.title).font(.subheadline.bold()).foregroundStyle(Theme.text)
                        Text(finding.detail).font(.caption).foregroundStyle(Theme.secondaryText)
                        if let drill = finding.drill {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "figure.golf").foregroundStyle(Theme.info)
                                Text(drill).foregroundStyle(Theme.text)
                            }
                            .font(.caption)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.info.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
        }
        .card()
    }
}

/// The ball's launch as the app estimated it from the video.
struct BallCard: View {
    let launch: BallLaunch

    var body: some View {
        let lines = BallFlight.lines(launch)
        VStack(alignment: .leading, spacing: 10) {
            Text("Ball (experimental)").eyebrow()
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(lines, id: \.title) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.title).font(.caption).foregroundStyle(Theme.secondaryText)
                        Text(line.value).font(.headline.monospacedDigit()).foregroundStyle(Theme.text)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            ForEach(lines.filter { $0.note != nil }, id: \.title) { line in
                Text(line.note ?? "").font(.caption2).foregroundStyle(Theme.secondaryText)
            }
            Text(BallFlight.caution(launch)).font(.caption2).foregroundStyle(Theme.secondaryText)
        }
        .card()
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
        if let pause = metrics.tempoParts.first(where: { $0.name == "Pause at the top" }) {
            out.append((pause.name, pause.value))
        }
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
            VStack(alignment: .leading, spacing: 10) {
                Text("Numbers").eyebrow()
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(rows, id: \.0) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.0).font(.caption).foregroundStyle(Theme.secondaryText)
                            Text(row.1).font(.title3.monospacedDigit().bold()).foregroundStyle(Theme.text)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                Text("Percentages are relative to your torso length. Downswing hand path: + means your hands come down farther from you than they went back, − means closer. The hand path is only flagged when it is farther outside than nearly all tour players; the plane numbers describe your hands, not the club, so they aren't graded. The pause at the top is how long your hands stay within a tenth of your torso length of their highest point. Slow-motion clips stretch the seconds but not the tempo ratio.")
                    .font(.caption2).foregroundStyle(Theme.secondaryText)
            }
            .card()
        }
    }
}
