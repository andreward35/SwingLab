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
                     context: ModelContext) async -> Swing? {
        isWorking = true
        progress = 0
        status = "Saving video…"
        defer { isWorking = false }
        do {
            let fileName = try VideoStore.adopt(tempURL)
            let swing = Swing(club: club, videoFileName: fileName, isLeftHanded: leftHanded,
                              cameraAngle: faceOn ? "faceOn" : "dtl")
            context.insert(swing)
            // If the allowance is used up but the phone says a new month has begun, confirm that online first.
            if !AccessStore.shared.canAnalyse, AccessStore.shared.awaitingOnlineCheck {
                status = "Checking the date…"
                await AccessStore.shared.checkDateOnline()
            }
            if AccessStore.shared.canAnalyse {
                try await runAnalysis(swing)
            }
            try? context.save()
            return swing
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Measures a swing that was saved without analysis (for example after an invite is entered).
    func analyse(_ swing: Swing, context: ModelContext) async {
        guard AccessStore.shared.canAnalyse, !isWorking else { return }
        isWorking = true
        progress = 0
        defer { isWorking = false }
        do {
            try await runAnalysis(swing)
            try? context.save()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runAnalysis(_ swing: Swing) async throws {
        let leftHanded = swing.isLeftHanded
        let faceOn = swing.isFaceOn

        status = "Tracking your body…"
        let url = swing.videoURL
        let track = try await Task.detached(priority: .userInitiated) {
            try await PoseExtractor.extract(url: url, targetFPS: 120) { p in
                Task { @MainActor in self.progress = p }
            }
        }.value

        status = "Measuring your swing…"
        var metrics = SwingAnalyzer(track: track, leftHanded: leftHanded, faceOn: faceOn).analyze()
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
            if let found = club {
                swing.clubData = try? JSONEncoder().encode(found)
                metrics = SwingAnalyzer(track: track, leftHanded: leftHanded, faceOn: faceOn, club: found,
                                        impactSoundTime: soundTime).analyze()
            }
        }
        metrics.ballStruck = ballStruck
        swing.metricsData = try JSONEncoder().encode(metrics)

        // The sound has done its job (timing impact). Unless asked to keep it, drop it from the saved
        // clip, so nearby conversations aren't stored. If that fails the clip is left as it was.
        if !UserDefaults.standard.bool(forKey: "keepClipSound") {
            status = "Removing sound…"
            await SoundRemover.strip(fileName: swing.videoFileName)
        }

        // A free analysis is only used up when a swing was actually found and measured.
        if metrics.impactTime != nil { AccessStore.shared.recordAnalysis() }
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
    @State private var showAccess = UserDefaults.standard.bool(forKey: "showAccess")

    @AppStorage("leftHanded") private var leftHanded = false
    @AppStorage("defaultClub") private var defaultClub = "7 Iron"
    @AppStorage("cameraAngle") private var cameraAngle = "dtl"
    @AppStorage("appTheme") private var theme = "system"
    @AppStorage("focusArea") private var focusRaw = FocusArea.auto.rawValue
    @AppStorage("voiceMode") private var voiceRaw = VoiceMode.whenOff.rawValue
    @AppStorage("rangeCompact") private var rangeCompact = true
    @AppStorage("headphoneCoach") private var headphoneCoach = true
    @State private var showSession = UserDefaults.standard.bool(forKey: "showSession")
    @State private var showPrivacy = UserDefaults.standard.bool(forKey: "showPrivacy")
    @AppStorage("rangeOnlyShots") private var onlyShots = false

    private var sessions: [(day: Date, swings: [Swing])] {
        let groups = Dictionary(grouping: swings) { Calendar.current.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Next swing") {
                    Picker("Club", selection: $defaultClub) {
                        ForEach(Swing.clubs, id: \.self) { Text($0) }
                    }
                    Picker("Working on", selection: $focusRaw) {
                        ForEach(FocusArea.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Picker("Speak results", selection: $voiceRaw) {
                        ForEach(VoiceMode.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Toggle("Quiet results in range mode", isOn: $rangeCompact)
                    Toggle("Coach me through headphones", isOn: $headphoneCoach)
                    Toggle("Keep real shots only (skip practice swings)", isOn: $onlyShots)
                    Toggle("Left-handed", isOn: $leftHanded)
                    Picker("Camera angle", selection: $cameraAngle) {
                        Text("Down the line").tag("dtl")
                        Text("Face-on").tag("faceOn")
                    }
                    Button { showPicker = true } label: {
                        Label("Import from Photos", systemImage: "photo.on.rectangle")
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showRange = true } label: {
                            Label("Range mode (hands-free)", systemImage: "dot.radiowaves.left.and.right")
                        }
                        Button { showCamera = true } label: {
                            Label("Record one clip", systemImage: "video")
                        }
                    }
                }

                if swings.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Filming tips").font(.headline)
                            Text("• Down the line: camera behind you, on your hand line, pointing at the target.")
                            Text("• Hand height, on a tripod or propped against your bag. Don't hand-hold.")
                            Text("• Whole body and club in frame, phone upright.")
                            Text("• One swing per clip, starting a second or two before takeaway.")
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }

                Section("Membership") {
                    Button { showAccess = true } label: {
                        HStack {
                            Label(AccessStore.shared.statusLine,
                                  systemImage: AccessStore.shared.invited ? "checkmark.seal.fill" : "ticket")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }

                Section {
                    NavigationLink {
                        PrivacyView()
                    } label: {
                        Label("Privacy and your data", systemImage: "hand.raised.fill")
                    }
                }

                Section("Appearance") {
                    Picker("Theme", selection: $theme) {
                        Text("System").tag("system")
                        Text("Dark").tag("dark")
                        Text("Light").tag("light")
                    }
                    .pickerStyle(.segmented)
                }

                ForEach(sessions, id: \.day) { session in
                    Section(session.day.formatted(date: .complete, time: .omitted)) {
                        ForEach(session.swings) { swing in
                            NavigationLink(value: swing) {
                                SwingRow(swing: swing)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                let swing = session.swings[index]
                                VideoStore.delete(swing.videoFileName)
                                context.delete(swing)
                            }
                        }
                    }
                }
            }
            .navigationTitle("SwingLab")
            .navigationDestination(for: Swing.self) { swing in
                SwingDetailView(swing: swing)
            }
            .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .videos)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                pickerItem = nil
                Task {
                    do {
                        if let movie = try await item.loadTransferable(type: PickedMovie.self) {
                            await importer.importVideo(from: movie.url, club: defaultClub,
                                                       leftHanded: leftHanded, faceOn: cameraAngle == "faceOn",
                                                       context: context)
                        }
                    } catch {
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
                // Launch argument used by the automated screenshot run: -openFirst YES.
                if UserDefaults.standard.bool(forKey: "openFirst"), path.isEmpty, let first = swings.first {
                    path = [first]
                }
            }
            .sheet(isPresented: $showSession) {
                // Launch argument used by the automated screenshot run: -showSession YES.
                if let latest = SessionSummary.latest(in: Array(swings.reversed())) {
                    SessionSummarySheet(summary: latest.summary) { showSession = false }
                }
            }
            .sheet(isPresented: $showPrivacy) {
                // Launch argument used by the automated screenshot run: -showPrivacy YES.
                NavigationStack { PrivacyView() }
            }
            .sheet(isPresented: $showAccess) {
                AccessSheet()
            }
            .fullScreenCover(isPresented: $showRange) {
                RangeModeView()
            }
            .overlay {
                if importer.isWorking {
                    VStack(spacing: 12) {
                        ProgressView(value: importer.progress)
                            .frame(width: 200)
                        Text(importer.status).font(.subheadline)
                    }
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .alert("Something went wrong",
                   isPresented: Binding(get: { importer.errorMessage != nil },
                                        set: { if !$0 { importer.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importer.errorMessage ?? "")
            }
        }
    }
}

struct SwingRow: View {
    let swing: Swing

    var body: some View {
        let metrics = swing.metrics
        let faults = metrics?.findings.filter { $0.severity == .fault }.count ?? 0
        let watches = metrics?.findings.filter { $0.severity == .watch }.count ?? 0

        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(swing.isFaceOn ? "\(swing.club) · face-on" : swing.club).font(.headline)
                Text(swing.date.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let ratio = metrics?.tempoRatio {
                Text(String(format: "%.1f:1", ratio))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if faults > 0 {
                Label("\(faults)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    .font(.caption)
            } else if watches > 0 {
                Label("\(watches)", systemImage: "eye.fill").foregroundStyle(.orange)
                    .font(.caption)
            } else if metrics?.tempoRatio != nil {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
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
