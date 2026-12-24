import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable

/// A video chosen from the Photos library, copied somewhere we can read it.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

/// The swings being measured right now, by any screen. Each screen has its own importer, so
/// without this a swing opened a second time while it is still being measured could be
/// measured twice at once: two free analyses for one swing, and two jobs writing one clip.
@MainActor
@Observable
final class MeasuringNow {
    static let shared = MeasuringNow()
    private(set) var ids: Set<UUID> = []

    /// False when that swing is already being measured.
    func begin(_ id: UUID) -> Bool { ids.insert(id).inserted }
    func end(_ id: UUID) { ids.remove(id) }
    func isMeasuring(_ id: UUID) -> Bool { ids.contains(id) }
}

/// Saves a new video, tracks the body in it and stores the measurements.
@MainActor
@Observable
final class SwingImporter {
    var isWorking = false
    var progress: Double = 0
    var status = ""
    var errorMessage: String?

    /// Saves a new clip. It is measured straight away if the user has an invite or free analyses left;
    /// otherwise it is kept for replay and can be measured later.
    @discardableResult
    func importVideo(from tempURL: URL, club: String, leftHanded: Bool, faceOn: Bool = false,
                     discardsPracticeSwings: Bool = false, camera: BallCamera? = nil,
                     context: ModelContext) async -> Swing? {
        isWorking = true
        progress = 0
        status = "Saving video…"
        // A phone that locks itself halfway makes the clip unreadable and the measuring fail.
        ScreenAwake.hold()
        defer {
            isWorking = false
            ScreenAwake.release()
        }
        do {
            let fileName = try VideoStore.adopt(tempURL)
            let swing = Swing(club: club, videoFileName: fileName, isLeftHanded: leftHanded,
                              cameraAngle: faceOn ? "faceOn" : "dtl")
            if let camera { swing.cameraData = try? JSONEncoder().encode(camera) }
            context.insert(swing)
            // The swing is in the list from here on and can be opened: its screen must not
            // offer to measure it a second time.
            let measuringID = swing.id
            _ = MeasuringNow.shared.begin(measuringID)
            defer { MeasuringNow.shared.end(measuringID) }
            // Saved before measuring starts, so a clip is never left on the phone without its entry
            // if the app is closed or stops partway.
            try? context.save()
            // If the allowance is used up but the phone says a new month has begun, confirm that online first.
            if !AccessStore.shared.canAnalyse, AccessStore.shared.awaitingOnlineCheck {
                status = "Checking the date…"
                await AccessStore.shared.checkDateOnline()
            }
            if AccessStore.shared.canAnalyse {
                try await runAnalysis(swing, discardsPracticeSwings: discardsPracticeSwings)
            } else {
                Diagnostics.note("Clip saved without measuring (no analyses left)")
            }
            try? context.save()
            return swing
        } catch is CancellationError {
            // The swing was deleted while it was being measured: nothing to report.
            Diagnostics.note("Measuring stopped: the swing was deleted")
            return nil
        } catch {
            Diagnostics.note("Import failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            // The clip itself is kept (it can be measured again later); only a copy that never
            // reached the store is removed.
            try? context.save()
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }
    }

    /// Shows the progress box while Photos hands the video over, which can take a while for a
    /// long clip or one that has to come down from iCloud.
    func beginFetching() {
        isWorking = true
        progress = 0
        status = "Getting the video from Photos…"
    }

    func endFetching() {
        isWorking = false
    }

    /// Measures a swing that was saved without analysis (for example after an invite is entered).
    func analyse(_ swing: Swing, context: ModelContext) async {
        guard !isWorking else { return }
        isWorking = true
        progress = 0
        ScreenAwake.hold()
        defer {
            isWorking = false
            ScreenAwake.release()
        }
        // As for a new clip: a new month's allowance is confirmed online first.
        if !AccessStore.shared.canAnalyse, AccessStore.shared.awaitingOnlineCheck {
            status = "Checking the date…"
            await AccessStore.shared.checkDateOnline()
        }
        let measuringID = swing.id
        guard AccessStore.shared.canAnalyse, MeasuringNow.shared.begin(measuringID) else { return }
        defer { MeasuringNow.shared.end(measuringID) }
        do {
            try await runAnalysis(swing)
            try? context.save()
        } catch is CancellationError {
            Diagnostics.note("Measuring stopped: the swing was deleted")
        } catch {
            Diagnostics.note("Measuring failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
        }
    }

    /// `discardsPracticeSwings`: range mode set to keep real shots only throws a swing with no
    /// strike away, so that swing does not use up a free analysis.
    private func runAnalysis(_ swing: Swing, discardsPracticeSwings: Bool = false) async throws {
        let leftHanded = swing.isLeftHanded
        let faceOn = swing.isFaceOn

        status = "Tracking your body…"
        let url = swing.videoURL
        let began = Date()
        let track = try await Task.detached(priority: .userInitiated) {
            try await PoseExtractor.extract(url: url, targetFPS: 120) { p in
                Task { @MainActor in self.progress = p }
            }
        }.value

        // The swing may have been deleted while its clip was being read.
        guard swing.modelContext != nil, !swing.isDeleted else { throw CancellationError() }
        status = "Measuring your swing…"
        var metrics = SwingAnalyzer(track: track, leftHanded: leftHanded, faceOn: faceOn).analyze()
        let span = (track.frames.last?.t ?? 0) - (track.frames.first?.t ?? 0)
        Diagnostics.note(String(format: "Body tracking: %d frames over %.1f s, took %.1f s, %@", track.frames.count, span,
                                Date().timeIntervalSince(began), faceOn ? "face-on" : "down the line"))
        if let tempo = metrics.tempoRatio, let back = metrics.backswingDuration, let down = metrics.downswingDuration {
            Diagnostics.note(String(format: "Swing found: tempo %.1f, backswing %.2f s, downswing %.2f s", tempo, back, down))
            // A slow-motion video from Photos can arrive with its slow section stretched out.
            if back > 2.5 || down > 0.8 {
                Diagnostics.note("That swing is far slower than any real one: the clip may be a slow-motion video played back stretched")
            }
        } else {
            Diagnostics.note("No full swing found in the clip")
        }
        swing.poseData = try JSONEncoder().encode(track)

        // Listen for the strike: it times impact precisely and tells a real shot from a practice swing.
        var soundTime: Double?
        var ballStruck: Bool?
        if let impact = metrics.impactTime {
            switch await ImpactSound.find(url: url, near: impact) {
            case .hit(let hit):
                soundTime = hit.time
                ballStruck = true
                metrics = SwingAnalyzer(track: track, leftHanded: leftHanded, faceOn: faceOn,
                                        impactSoundTime: soundTime).analyze()
            case .noStrike:
                ballStruck = false
            case .noAudio:
                break
            }
            let heard = ballStruck == true ? "heard" : (ballStruck == false ? "not heard" : "clip has no sound")
            Diagnostics.note("Strike sound: " + heard)
        }

        // Experimental club tracking: a second pass over the video. Failure here never blocks the import.
        if !faceOn, metrics.impactTime != nil {
            status = "Tracking the club…"
            progress = 0
            let firstPass = metrics
            let club = try? await Task.detached(priority: .userInitiated) {
                try await ClubTracker.track(url: url, pose: track, metrics: firstPass) { p in
                    Task { @MainActor in self.progress = p }
                }
            }.value
            Diagnostics.note(club == nil ? "Club tracking: nothing found" : "Club tracking: found")
            guard swing.modelContext != nil, !swing.isDeleted else { throw CancellationError() }
            if let found = club {
                swing.clubData = try? JSONEncoder().encode(found)
                metrics = SwingAnalyzer(track: track, leftHanded: leftHanded, faceOn: faceOn, club: found,
                                        impactSoundTime: soundTime).analyze()
            }
        }
        metrics.ballStruck = ballStruck
        swing.metricsData = try JSONEncoder().encode(metrics)

        // Experimental: the ball's launch, from the pictures round impact. Not for a swing
        // with no strike heard, and failure here never blocks the import either.
        if let impact = metrics.impactTime, ballStruck != false, !metrics.pictureMoved {
            status = "Looking for the ball…"
            let ballBegan = Date()
            let camera = swing.ballCamera
            let outcome = try? await Task.detached(priority: .userInitiated) {
                try await BallMeasure.measure(url: url, impactTime: impact, pose: track, faceOn: faceOn, camera: camera)
            }.value
            guard swing.modelContext != nil, !swing.isDeleted else { throw CancellationError() }
            Diagnostics.note(String(format: "Ball: %@, took %.1f s", outcome?.note ?? "the clip could not be read", Date().timeIntervalSince(ballBegan)))
            if let found = outcome?.measured {
                swing.ballData = try? JSONEncoder().encode(found)
            }
        }

        // The sound has done its job (timing impact). Unless asked to keep it, drop it from the saved
        // clip, so nearby conversations aren't stored. If that fails the clip is left as it was.
        if !UserDefaults.standard.bool(forKey: "keepClipSound") {
            status = "Removing sound…"
            let silent = await SoundRemover.stripOrRemember(fileName: swing.videoFileName)
            Diagnostics.note(silent ? "Sound removal: done" : "Sound removal: failed, will be tried again when the app next opens")
        }

        // A free analysis is only used up when a swing was actually found and measured, and
        // not by a practice swing that is about to be thrown away.
        if metrics.impactTime != nil, !(discardsPracticeSwings && ballStruck == false) {
            AccessStore.shared.recordAnalysis()
        }
    }
}

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Swing.date, order: .reverse) private var swings: [Swing]

    @State private var importer = SwingImporter()
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var showCamera = false
    @State private var showRange = false
    @State private var path: [Swing] = []
    @State private var notice: String?
    // Launch arguments used by the automated screenshot run: -showAccess, -showSession, -showPrivacy, -showSettings, -showDiagnostics YES.
    @State private var showAccess = UserDefaults.standard.bool(forKey: "showAccess")
    @State private var showSession = UserDefaults.standard.bool(forKey: "showSession")
    @State private var showPrivacy = UserDefaults.standard.bool(forKey: "showPrivacy")
    @State private var showSettings = UserDefaults.standard.bool(forKey: "showSettings")
    @State private var showDiagnostics = UserDefaults.standard.bool(forKey: "showDiagnostics")
    // Course mode is off unless turned on in Settings. -showCourse YES is the screenshot run's.
    @AppStorage("courseMode") private var courseMode = false
    @State private var showCourse = UserDefaults.standard.bool(forKey: "showCourse")

    @AppStorage("leftHanded") private var leftHanded = false
    @AppStorage("defaultClub") private var defaultClub = "7 Iron"
    @AppStorage("cameraAngle") private var cameraAngle = "dtl"
    @AppStorage("focusArea") private var focusRaw = FocusArea.auto.rawValue

    private var sessions: [(day: Date, swings: [Swing])] {
        let groups = Dictionary(grouping: swings) { Calendar.current.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }

    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    private var focusName: String {
        PracticeChoice(raw: focusRaw).title
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    hero
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    MenuRow(title: "Club", value: defaultClub) {
                        Picker("Club", selection: $defaultClub) {
                            ForEach(Swing.clubs, id: \.self) { Text($0) }
                        }
                    }
                    .listRowBackground(Theme.surface)
                    MenuRow(title: "Working on", value: focusName) {
                        Picker("Working on", selection: $focusRaw) {
                            Text(FocusArea.auto.title).tag(FocusArea.auto.rawValue)
                            Section("My miss is…") {
                                ForEach(Miss.allCases) { Text($0.title).tag(PracticeChoice.miss($0).raw) }
                            }
                            Section("One thing") {
                                ForEach(FocusArea.measured) { Text($0.title).tag($0.rawValue) }
                            }
                        }
                    }
                    .listRowBackground(Theme.surface)
                    MenuRow(title: "Camera angle", value: cameraAngle == "faceOn" ? "Face-on" : "Down the line") {
                        Picker("Camera angle", selection: $cameraAngle) {
                            Text("Down the line").tag("dtl")
                            Text("Face-on").tag("faceOn")
                        }
                    }
                    .listRowBackground(Theme.surface)
                } header: {
                    Text("Next swing")
                }

                if let latest = SessionSummary.latest(in: Array(swings.reversed())), latest.summary.measuredCount >= 2 {
                    Section {
                        Button { showSession = true } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(latest.summary.headline)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.text)
                                    Text("\(latest.summary.swingCount) swings · \(latest.date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.surface)
                    } header: {
                        Text("Last session")
                    }
                }

                if swings.isEmpty {
                    Section {
                        tip("camera.viewfinder", "Down the line: camera behind you, on your hand line, pointing at the target.")
                        tip("arrow.up.and.down", "Hand height, on a tripod or propped against your bag. Don't hand-hold.")
                        tip("figure.golf", "Whole body and club in frame, phone upright.")
                        tip("1.circle", "One swing per clip, starting a second or two before takeaway.")
                    } header: {
                        Text("Filming tips")
                    }
                }

                ForEach(sessions, id: \.day) { session in
                    Section {
                        ForEach(session.swings) { swing in
                            NavigationLink(value: swing) {
                                SwingRow(swing: swing)
                            }
                            .listRowBackground(Theme.surface)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                let swing = session.swings[index]
                                VideoStore.delete(swing.videoFileName)
                                context.delete(swing)
                            }
                        }
                    } header: {
                        Text(session.day.formatted(date: .complete, time: .omitted))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .navigationTitle("SwingLab")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: Swing.self) { swing in
                SwingDetailView(swing: swing)
            }
            // The clip as it is on the phone: the default may hand over a re-made copy, which
            // takes longer and can have a slow-motion video's slow part stretched into it.
            .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .videos,
                          preferredItemEncoding: .current)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                pickerItem = nil
                guard !importer.isWorking else { return }
                importer.beginFetching()
                Task {
                    do {
                        if let movie = try await item.loadTransferable(type: PickedMovie.self) {
                            await importer.importVideo(from: movie.url, club: defaultClub,
                                                       leftHanded: leftHanded, faceOn: cameraAngle == "faceOn",
                                                       context: context)
                        } else {
                            importer.endFetching()
                            Diagnostics.note("Import from Photos: nothing was handed over")
                            notice = "Photos didn't hand over that video. Try again, or pick another clip."
                        }
                    } catch {
                        importer.endFetching()
                        Diagnostics.note("Import from Photos failed: \(error.localizedDescription)")
                        importer.errorMessage = error.localizedDescription
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraRecorder { url in
                    showCamera = false
                    guard let url else { return }
                    Task {
                        await importer.importVideo(from: url, club: defaultClub,
                                                   leftHanded: leftHanded, faceOn: cameraAngle == "faceOn",
                                                   context: context)
                    }
                }
                .ignoresSafeArea()
            }
            .onChange(of: swings.count, initial: true) { _, _ in
                // Launch arguments used by the automated screenshot run: -openFirst YES opens the
                // newest swing, -openOldest YES the oldest (the demo swing with the most remarks).
                if UserDefaults.standard.bool(forKey: "openFirst"), path.isEmpty, let first = swings.first {
                    path = [first]
                } else if UserDefaults.standard.bool(forKey: "openOldest"), path.isEmpty, let oldest = swings.last {
                    path = [oldest]
                }
            }
            .sheet(isPresented: $showSession) {
                if let latest = SessionSummary.latest(in: Array(swings.reversed())) {
                    SessionSummarySheet(summary: latest.summary) { showSession = false }
                }
            }
            .sheet(isPresented: $showPrivacy) {
                NavigationStack { PrivacyView() }
                    .tint(Theme.accent)
            }
            .sheet(isPresented: $showAccess) {
                AccessSheet()
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet()
            }
            .sheet(isPresented: $showDiagnostics) {
                NavigationStack { DiagnosticsView() }
                    .tint(Theme.accent)
            }
            .fullScreenCover(isPresented: $showRange) {
                RangeModeView()
            }
            .fullScreenCover(isPresented: $showCourse) {
                CourseModeView()
            }
            .overlay {
                if importer.isWorking {
                    ZStack {
                        // Covers the screen so nothing underneath can be tapped or swiped away
                        // while a clip is being measured.
                        Color.black.opacity(0.45).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView(value: importer.progress)
                                .frame(width: 200)
                            Text(importer.status).font(.subheadline).foregroundStyle(Theme.text)
                        }
                        .padding(24)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    }
                }
            }
            .alert("Something went wrong",
                   isPresented: Binding(get: { importer.errorMessage != nil },
                                        set: { if !$0 { importer.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importer.errorMessage ?? "")
            }
            .alert("SwingLab",
                   isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(notice ?? "")
            }
        }
    }

    /// The top of the home screen: the range session first, single clips second.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("At the range").eyebrow()
                // The explanation is for a first visit; once there are swings it makes room for them.
                if swings.isEmpty {
                    Text("Prop the phone up behind you and swing. Each swing is measured hands-free, with one quiet line between shots.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
            }

            Button {
                if hasCamera { showRange = true } else { notice = "A range session needs a camera, and this device doesn't have one." }
            } label: {
                Label("Start a range session", systemImage: "dot.radiowaves.left.and.right")
            }
            .buttonStyle(PrimaryButtonStyle())

            HStack(spacing: 10) {
                Button {
                    if hasCamera { showCamera = true } else { notice = "Recording needs a camera, and this device doesn't have one." }
                } label: {
                    Label("Record a clip", systemImage: "video")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button { showPicker = true } label: {
                    Label("Import video", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            if courseMode {
                Button { showCourse = true } label: {
                    Label("On the course", systemImage: "flag")
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            Button { showAccess = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: AccessStore.shared.invited ? "checkmark.seal.fill" : "ticket")
                    Text(AccessStore.shared.statusLine)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .card(padding: 18)
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.info)
                .frame(width: 24)
            Text(text).foregroundStyle(Theme.text)
        }
        .font(.subheadline)
        .listRowBackground(Theme.surface)
    }
}

/// The options that rarely change, kept off the home screen.
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showAccess = false

    @AppStorage("leftHanded") private var leftHanded = false
    @AppStorage("appTheme") private var theme = "dark"
    @AppStorage("voiceMode") private var voiceRaw = VoiceMode.whenOff.rawValue
    @AppStorage("rangeCompact") private var rangeCompact = true
    @AppStorage("headphoneCoach") private var headphoneCoach = true
    @AppStorage("rangeOnlyShots") private var onlyShots = false
    /// 0 keeps every swing's video. Otherwise videos older than this many days are removed when
    /// the app opens; the measurements are always kept.
    @AppStorage("keepVideoDays") private var keepVideoDays = 0
    @State private var videoSpace: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Voice", selection: $voiceRaw) {
                        ForEach(VoiceMode.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Toggle("Coach me through headphones", isOn: $headphoneCoach)
                    Toggle("Quiet one-line results", isOn: $rangeCompact)
                    Toggle("Keep real shots only", isOn: $onlyShots)
                } header: {
                    Text("Range sessions")
                } footer: {
                    Text("With headphones connected you hear a short cue after every swing. \"Keep real shots only\" skips practice swings.")
                }

                Section {
                    Toggle("Left-handed", isOn: $leftHanded)
                } header: {
                    Text("You")
                } footer: {
                    Text("Normally detected from your backswing; the switch is a fallback.")
                }

                CourseSettingsSection()

                Section {
                    Picker("Keep swing videos", selection: $keepVideoDays) {
                        ForEach(VideoKeeping.choices, id: \.self) { days in
                            Text(VideoKeeping.title(days: days)).tag(days)
                        }
                    }
                    if let videoSpace {
                        LabeledContent("Videos on this iPhone", value: videoSpace)
                    }
                } header: {
                    Text("Storage")
                } footer: {
                    Text(keepVideoDays == 0
                         ? "Slow-motion video takes a lot of room. Every swing's video is kept until you delete the swing."
                         : "The next time the app opens, swings older than this lose their video. Their measurements, trends and body lines are kept, and so is the video of any swing you wrote notes on or drew on.")
                }

                Section {
                    Picker("Theme", selection: $theme) {
                        Text("Dark").tag("dark")
                        Text("Light").tag("light")
                        Text("System").tag("system")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Appearance")
                }

                Section {
                    Button { showAccess = true } label: {
                        HStack {
                            Label(AccessStore.shared.statusLine,
                                  systemImage: AccessStore.shared.invited ? "checkmark.seal.fill" : "ticket")
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    NavigationLink {
                        PrivacyView()
                    } label: {
                        Label("Privacy and your data", systemImage: "hand.raised.fill")
                            .foregroundStyle(Theme.text)
                    }
                } header: {
                    Text("Membership and privacy")
                }

                Section {
                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        Label("Diagnostics", systemImage: "stethoscope")
                            .foregroundStyle(Theme.text)
                    }
                } footer: {
                    Text("A record of what the app did, to send if something goes wrong. It stays on this iPhone unless you share it.")
                }
            }
            .themedList()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showAccess) {
                AccessSheet()
            }
            .task {
                videoSpace = ByteCountFormatter.string(fromByteCount: VideoStore.bytesUsed(), countStyle: .file)
            }
        }
        .tint(Theme.accent)
    }
}

/// One swing in the list: the worst thing about it (or that it was clean), the club and the tempo.
struct SwingRow: View {
    let swing: Swing

    var body: some View {
        let metrics = swing.metrics
        let rows = metrics.map { m in FocusArea.measured.compactMap { $0.row(m) } } ?? []
        let worst = rows.first(where: { $0.severity == .fault }) ?? rows.first(where: { $0.severity == .watch })
        let found = metrics?.tempoRatio != nil
        let severity: Severity? = worst?.severity ?? (found ? .good : nil)
        let verdict = worst?.headline ?? (found ? "Nothing off" : (metrics == nil ? "Not measured" : "No full swing found"))

        HStack(spacing: 12) {
            Image(systemName: severity?.symbol ?? "video.fill")
                .font(.title3)
                .foregroundStyle(severity?.color ?? Theme.secondaryText)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(swing.isFaceOn ? "\(swing.club) · face-on" : swing.club)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text(verdict)
                    .font(.caption)
                    .foregroundStyle(worst == nil ? Theme.secondaryText : (severity?.color ?? Theme.secondaryText))
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let ratio = metrics?.tempoRatio {
                    Text(String(format: "%.1f : 1", ratio))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.text)
                }
                Text(swing.date.formatted(date: .omitted, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }
}

/// The system camera, in video mode.
struct CameraRecorder: UIViewControllerRepresentable {
    var onFinish: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.movie.identifier]
        picker.cameraCaptureMode = .video
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (URL?) -> Void
        init(onFinish: @escaping (URL?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.mediaURL] as? URL)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
