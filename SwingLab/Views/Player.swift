import SwiftUI
import AVFoundation
import Observation

/// Wraps an AVPlayer with the controls swing review needs: slow motion, frame stepping, exact seeking.
@MainActor
@Observable
final class PlayerController {
    let player: AVPlayer
    var currentTime: Double = 0
    var duration: Double = 0
    var isPlaying = false
    var rate: Float = 1
    var videoSize = CGSize(width: 9, height: 16)
    /// When set, playback jumps back to the start of this range on reaching its end.
    var loopRange: ClosedRange<Double>?

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var closed = false
    // Dragging the scrubber asks for a new position many times a second, and an exact jump takes
    // longer than that. Only one jump runs at a time; the newest position asked for goes next.
    @ObservationIgnored private var wanted: Double?
    @ObservationIgnored private var jumpBegan: Date?

    init(url: URL) {
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .pause
        observe()

        Task { [weak self] in
            let asset = item.asset
            if let d = try? await asset.load(.duration), d.seconds.isFinite {
                self?.duration = d.seconds
            }
            if let track = try? await asset.loadTracks(withMediaType: .video).first,
               let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                let r = CGRect(origin: .zero, size: size).applying(transform)
                if r.width != 0, r.height != 0 {
                    self?.videoSize = CGSize(width: abs(r.width), height: abs(r.height))
                }
            }
        }
    }

    /// Has the player report where the clip is about sixty times a second. The player counts
    /// that interval in the clip's own time, so in slow motion it is shortened to match:
    /// otherwise the lines and the slider would move in steps at a quarter speed.
    private func observe() {
        guard !closed else { return }
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        let step = Double(min(1, max(0.05, rate))) / 60
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: step, preferredTimescale: 60_000),
                                                      queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                guard let self, seconds.isFinite else { return }
                // While a jump is under way the player still reports where it was, which would
                // make the scrubber flick back under the finger.
                if self.jumpBegan != nil || self.wanted != nil { return }
                self.currentTime = seconds
                // Only a clip that is playing goes round again. This is also called after a
                // jump, and a paused clip dragged to the end of its range must stay there
                // instead of going back to the start and playing by itself.
                if self.isPlaying, let loop = self.loopRange, self.duration > 0,
                   seconds >= min(loop.upperBound, self.duration - 0.1) {
                    self.seek(to: loop.lowerBound)
                    self.player.rate = self.rate
                    return
                }
                self.isPlaying = self.player.rate != 0
            }
        }
    }

    func teardown() {
        closed = true
        player.pause()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
    }

    func play() {
        if duration > 0, currentTime >= duration - 0.05 { seek(to: 0) }
        player.rate = rate
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        if isPlaying { player.rate = newRate }
        observe()
    }

    func seek(to time: Double) {
        let t = max(0, duration > 0 ? min(time, duration) : time)
        currentTime = t
        wanted = t
        jump()
    }

    private func jump() {
        // A jump that hasn't reported back within a second is not waited for any longer.
        if let began = jumpBegan, Date().timeIntervalSince(began) < 1 { return }
        guard let target = wanted else { return }
        wanted = nil
        jumpBegan = Date()
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.jumpBegan = nil
                self.jump()
            }
        }
    }

    func step(_ frames: Int) {
        pause()
        player.currentItem?.step(byCount: frames)
    }
}

/// A bare video surface (no system controls) so overlays can sit on top.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

/// Scrubber, play/pause, frame step, speed and jump-to-position buttons.
struct TransportBar: View {
    let controller: PlayerController
    var metrics: SwingMetrics?
    /// Where to look for each scorecard line that is off: a dot above the slider and a button.
    var marks: [TimelineMark] = []

    private static let rates: [Float] = [1, 0.5, 0.25, 0.125]

    var body: some View {
        VStack(spacing: 6) {
            if !marks.isEmpty, controller.duration > 0 {
                GeometryReader { geo in
                    // The slider's knob stops half its own width short of each end.
                    let inset: CGFloat = 14
                    let usable: CGFloat = max(1, geo.size.width - inset * 2)
                    ForEach(marks) { mark in
                        let share: CGFloat = CGFloat(min(1, max(0, mark.time / controller.duration)))
                        Circle()
                            .fill(mark.severity.color)
                            .frame(width: 7, height: 7)
                            .position(x: inset + usable * share, y: geo.size.height / 2)
                    }
                }
                .frame(height: 8)
                .accessibilityHidden(true)
            }
            Slider(value: Binding(get: { controller.currentTime },
                                  set: { controller.pause(); controller.seek(to: $0) }),
                   in: 0...max(controller.duration, 0.01))

            HStack(spacing: 18) {
                Button { controller.step(-1) } label: { Image(systemName: "backward.frame.fill") }
                Button { controller.togglePlay() } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 32)
                }
                Button { controller.step(1) } label: { Image(systemName: "forward.frame.fill") }

                Menu {
                    ForEach(Self.rates, id: \.self) { r in
                        Button(Self.rateLabel(r)) { controller.setRate(r) }
                    }
                } label: {
                    Text(Self.rateLabel(controller.rate))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.raised, in: Capsule())
                }

                Spacer()
            }

            if let metrics, metrics.impactTime != nil {
                HStack(spacing: 10) {
                    Text("Jump to").font(.caption).foregroundStyle(Theme.secondaryText)
                    phaseButton("Address", metrics.addressTime)
                    phaseButton("Top", metrics.topTime)
                    phaseButton("Impact", metrics.impactTime)
                    Spacer()
                }
            }

            if !marks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        Text("Look at").font(.caption).foregroundStyle(Theme.secondaryText)
                        ForEach(marks) { mark in
                            Button { controller.pause(); controller.seek(to: mark.time) } label: {
                                HStack(spacing: 5) {
                                    Circle().fill(mark.severity.color).frame(width: 7, height: 7)
                                    Text(mark.name)
                                }
                            }
                            .buttonStyle(ChipButtonStyle())
                            .fixedSize()
                            .accessibilityLabel("\(mark.name): \(mark.headline)")
                        }
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(Theme.background)
    }

    @ViewBuilder
    private func phaseButton(_ title: String, _ time: Double?) -> some View {
        if let time {
            Button(title) { controller.pause(); controller.seek(to: time) }
                .buttonStyle(ChipButtonStyle())
                .fixedSize()
        }
    }

    static func rateLabel(_ r: Float) -> String {
        switch r {
        case 1: return "1×"
        case 0.5: return "½×"
        case 0.25: return "¼×"
        default: return "⅛×"
        }
    }
}
