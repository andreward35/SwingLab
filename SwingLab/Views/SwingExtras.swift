import SwiftUI
import AVFoundation
import ReplayKit

// MARK: - Swing sequence image

/// Builds a single picture of the key positions, side by side.
enum SwingSequence {

    static func make(url: URL, metrics: SwingMetrics) async -> UIImage? {
        guard let a = metrics.addressTime, let t = metrics.topTime, let i = metrics.impactTime else { return nil }
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let finish = min(max(duration - 0.05, i), i + (i - t) * 2.5)

        let stops: [(String, Double)] = [
            ("Address", a),
            ("Takeaway", a + (t - a) * 0.45),
            ("Top", t),
            ("Downswing", t + (i - t) * 0.6),
            ("Impact", i),
            ("Finish", finish)
        ]

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 720, height: 720)

        var frames: [(String, UIImage)] = []
        for (label, time) in stops {
            let cmTime = CMTime(seconds: max(0, time), preferredTimescale: 600)
            if let result = try? await generator.image(at: cmTime) {
                frames.append((label, UIImage(cgImage: result.image)))
            }
        }
        guard let first = frames.first else { return nil }

        let cell = first.1.size
        let labelHeight: CGFloat = 48
        let size = CGSize(width: cell.width * CGFloat(frames.count), height: cell.height + labelHeight)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 26),
                .foregroundColor: UIColor.white,
                .paragraphStyle: style
            ]
            for (index, frame) in frames.enumerated() {
                let x = CGFloat(index) * cell.width
                frame.1.draw(in: CGRect(x: x, y: 0, width: cell.width, height: cell.height))
                (frame.0 as NSString).draw(in: CGRect(x: x, y: cell.height + 8, width: cell.width, height: labelHeight - 8),
                                           withAttributes: attributes)
            }
        }
    }
}

struct SequenceSheet: View {
    let swing: Swing
    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    VStack(spacing: 16) {
                        ScrollView(.horizontal) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 360)
                        }
                        ShareLink(item: Image(uiImage: image),
                                  preview: SharePreview("Swing sequence", image: Image(uiImage: image))) {
                            Label("Share or save", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else if failed {
                    ContentUnavailableView("No sequence available",
                                           systemImage: "photo",
                                           description: Text("This needs a clip where the app found address, top and impact."))
                } else {
                    ProgressView("Building sequence…")
                }
            }
            .padding()
            .navigationTitle("Swing sequence")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            guard let metrics = swing.metrics else { failed = true; return }
            let result = await SwingSequence.make(url: swing.videoURL, metrics: metrics)
            image = result
            failed = result == nil
        }
    }
}

// MARK: - Voice-over lesson recording

/// Records the screen and your microphone while you scrub, draw and talk,
/// producing a video you can send to a coach or keep as a note to yourself.
@MainActor
@Observable
final class LessonRecorder {
    var isRecording = false
    var outputURL: URL?
    var errorMessage: String?

    func start() {
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable else {
            errorMessage = "Screen recording isn't available right now."
            return
        }
        recorder.isMicrophoneEnabled = true
        recorder.startRecording { error in
            let message = error?.localizedDescription
            Task { @MainActor in
                if let message {
                    self.errorMessage = message
                } else {
                    self.isRecording = true
                }
            }
        }
    }

    func stop() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwingLab-lesson-\(Int(Date().timeIntervalSince1970)).mp4")
        RPScreenRecorder.shared().stopRecording(withOutput: url) { error in
            let message = error?.localizedDescription
            Task { @MainActor in
                self.isRecording = false
                if let message {
                    self.errorMessage = message
                } else {
                    self.outputURL = url
                }
            }
        }
    }
}

struct LessonShareSheet: View {
    let url: URL

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
            Text("Voice-over recorded").font(.headline)
            Text("Send it to your coach or save it to Photos.")
                .font(.subheadline).foregroundStyle(.secondary)
            ShareLink(item: url) {
                Label("Share video", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .presentationDetents([.medium])
    }
}
