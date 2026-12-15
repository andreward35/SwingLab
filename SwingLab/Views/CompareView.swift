import SwiftUI
import SwiftData

/// Two swings side by side or ghosted on top of each other,
/// lined up by swing position rather than by clock time.
struct CompareView: View {
    @Query(sort: \Swing.date, order: .reverse) private var allSwings: [Swing]
    /// Comparing needs the pictures: swings whose video was removed to save space are left out.
    private var swings: [Swing] { allSwings.filter { $0.hasVideo } }

    @State private var leftID: UUID?
    @State private var rightID: UUID?
    @State private var left: PlayerController?
    @State private var right: PlayerController?
    @State private var offset: Double = 0        // seconds relative to impact
    @State private var showSkeleton = true
    @State private var isPlaying = false
    @State private var rate: Float = 0.25
    @State private var ghostMode = false
    @State private var ghostOpacity = 0.5

    private func swing(_ id: UUID?) -> Swing? { swings.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            Group {
                if swings.count < 2 {
                    ContentUnavailableView("Need two swings",
                                           systemImage: "rectangle.split.2x1",
                                           description: Text("Import at least two swings to compare them."))
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            if leftID == nil { leftID = swings.first?.id }
            if rightID == nil { rightID = swings.dropFirst().first?.id }
        }
        .onChange(of: leftID, initial: true) { _, id in
            left?.teardown()
            left = swing(id).map { PlayerController(url: $0.videoURL) }
            isPlaying = false
        }
        .onChange(of: rightID, initial: true) { _, id in
            right?.teardown()
            right = swing(id).map { PlayerController(url: $0.videoURL) }
            isPlaying = false
        }
        .onDisappear { pauseBoth() }
    }

    private var content: some View {
        VStack(spacing: 8) {
            Picker("Layout", selection: $ghostMode) {
                Text("Side by side").tag(false)
                Text("Ghost overlay").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            HStack(spacing: 4) {
                swingPicker($leftID)
                swingPicker($rightID)
            }

            if ghostMode {
                ZStack {
                    video(leftID, left)
                    if let right {
                        PlayerLayerView(player: right.player)
                            .opacity(ghostOpacity)
                            .allowsHitTesting(false)
                    }
                }
                HStack {
                    Text("Ghost").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $ghostOpacity, in: 0...1)
                }
                .padding(.horizontal)
            } else {
                HStack(spacing: 4) {
                    video(leftID, left)
                    video(rightID, right)
                }
            }

            controls
        }
    }

    private func swingPicker(_ id: Binding<UUID?>) -> some View {
        Picker("Swing", selection: id) {
            ForEach(swings) { s in
                Text(s.label).tag(Optional(s.id))
            }
        }
        .pickerStyle(.menu)
        .font(.caption)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func video(_ id: UUID?, _ controller: PlayerController?) -> some View {
        if let controller, let s = swing(id) {
            ComparePane(swing: s, controller: controller, showSkeleton: showSkeleton)
                .id(s.id)
        } else {
            Color.black
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Around impact").font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(get: { offset },
                                      set: { offset = $0; pauseBoth(); seekBothAroundImpact() }),
                       in: -1.5...1.0)
                Text(String(format: "%+.2fs", offset)).font(.caption.monospacedDigit())
            }

            HStack(spacing: 16) {
                Button { stepBoth(-1) } label: { Image(systemName: "backward.frame.fill") }
                Button { isPlaying ? pauseBoth() : playBoth() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 32)
                }
                Button { stepBoth(1) } label: { Image(systemName: "forward.frame.fill") }

                Menu {
                    ForEach([Float(1), 0.5, 0.25, 0.125], id: \.self) { r in
                        Button(TransportBar.rateLabel(r)) {
                            rate = r
                            left?.setRate(r)
                            right?.setRate(r)
                        }
                    }
                } label: {
                    Text(TransportBar.rateLabel(rate))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.raised, in: Capsule())
                }

                Spacer()
                Toggle("Skeleton", isOn: $showSkeleton)
                    .toggleStyle(ChipToggleStyle())
            }

            HStack {
                Button("Address") { jump { $0.addressTime } }
                Button("Top") { jump { $0.topTime } }
                Button("Impact") { jump { $0.impactTime } }
            }
            .buttonStyle(ChipButtonStyle())
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    // MARK: Synchronised controls

    private func playBoth() {
        left?.setRate(rate)
        right?.setRate(rate)
        left?.play()
        right?.play()
        isPlaying = true
    }

    private func pauseBoth() {
        left?.pause()
        right?.pause()
        isPlaying = false
    }

    private func stepBoth(_ frames: Int) {
        isPlaying = false
        left?.step(frames)
        right?.step(frames)
    }

    private func jump(_ time: (SwingMetrics) -> Double?) {
        pauseBoth()
        if let l = left, let m = swing(leftID)?.metrics, let t = time(m) { l.seek(to: t) }
        if let r = right, let m = swing(rightID)?.metrics, let t = time(m) { r.seek(to: t) }
        offset = 0
    }

    private func seekBothAroundImpact() {
        if let l = left {
            let base = swing(leftID)?.metrics?.impactTime ?? 1.5
            l.seek(to: base + offset)
        }
        if let r = right {
            let base = swing(rightID)?.metrics?.impactTime ?? 1.5
            r.seek(to: base + offset)
        }
    }
}

struct ComparePane: View {
    let swing: Swing
    let controller: PlayerController
    var showSkeleton: Bool

    @State private var track: PoseTrack?

    var body: some View {
        VideoStage(controller: controller, track: track, metrics: swing.metrics,
                   leftHanded: swing.metrics?.detectedLeftHanded ?? swing.isLeftHanded,
                   showSkeleton: showSkeleton, showReference: showSkeleton,
                   drawings: .constant(swing.drawings), tool: .none)
            .task {
                let data = swing.poseData
                track = await Task.detached {
                    guard let data else { return nil as PoseTrack? }
                    return try? JSONDecoder().decode(PoseTrack.self, from: data)
                }.value
            }
    }
}
