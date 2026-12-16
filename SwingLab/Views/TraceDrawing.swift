import SwiftUI
import AVFoundation

/// The colours of the swing line. They sit on video, so they are the same in the light theme.
enum TraceStyle {
    static let back = Color(red: 0.224, green: 0.784, blue: 0.941)      // the Night style's blue
    static let down = Color(red: 0.776, green: 0.957, blue: 0.196)      // the Night style's lime
    static let through = Color.white

    static func colour(_ part: SwingTrace.Part) -> Color {
        switch part {
        case .back: return back
        case .down: return down
        case .through: return through
        }
    }
    static func name(_ part: SwingTrace.Part) -> String {
        switch part {
        case .back: return "Back"
        case .down: return "Down"
        case .through: return "Through"
        }
    }
}

extension OverlayRenderer {
    /// A smooth curve through tracked points (given as fractions of the picture).
    static func curve(_ points: [SwingTrace.Point], rect: CGRect) -> Path {
        var path = Path()
        let p = points.map { map(CGPoint(x: $0.x, y: $0.y), rect) }
        guard let first = p.first else { return path }
        path.move(to: first)
        if p.count > 2 {
            for i in 1..<(p.count - 1) {
                let between = CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2)
                path.addQuadCurve(to: between, control: p[i])
            }
        }
        if p.count > 1 { path.addLine(to: p[p.count - 1]) }
        return path
    }

    /// A bright line with a soft glow round it. `fade` lets it die away toward its end.
    private static func glow(_ context: GraphicsContext, _ path: Path, colour: Color, width: CGFloat,
                             fade: (from: CGPoint, to: CGPoint)?) {
        func shade(_ opacity: Double) -> GraphicsContext.Shading {
            guard let fade else { return .color(colour.opacity(opacity)) }
            return .linearGradient(Gradient(colors: [colour.opacity(opacity), colour.opacity(opacity * 0.2)]),
                                   startPoint: fade.from, endPoint: fade.to)
        }
        func line(_ times: CGFloat) -> StrokeStyle {
            StrokeStyle(lineWidth: width * times, lineCap: .round, lineJoin: .round)
        }
        context.stroke(path, with: shade(0.10), style: line(4))
        context.stroke(path, with: shade(0.26), style: line(2.1))
        context.stroke(path, with: shade(1), style: line(1))
    }

    /// The swing as one glowing line: blue going back, lime coming down, white through the ball.
    /// With `time` inside the swing the line is drawn up to that moment, over a faint copy of
    /// the whole of it. Before the swing starts, after it ends, or with no time, all of it shows.
    static func drawTrace(_ context: GraphicsContext, trace: SwingTrace, upTo time: Double?, rect: CGRect) {
        var layer = context
        layer.clip(to: Path(rect))
        let width = max(3, min(rect.width, rect.height) * 0.012)
        var playing = false
        if let time, let start = trace.start, let end = trace.end { playing = time > start && time < end }

        for part in SwingTrace.Part.allCases {
            let whole = trace.points(part)
            guard whole.count >= 2, let first = whole.first, let last = whole.last else { continue }
            let colour = TraceStyle.colour(part)
            // The follow-through fades out toward the finish.
            let fade = part == .through
                ? (from: map(CGPoint(x: first.x, y: first.y), rect), to: map(CGPoint(x: last.x, y: last.y), rect))
                : nil
            if playing, let time {
                layer.stroke(curve(whole, rect: rect), with: .color(colour.opacity(0.22)),
                             style: StrokeStyle(lineWidth: max(1.5, width * 0.45), lineCap: .round, lineJoin: .round))
                let drawn = trace.points(part, upTo: time)
                if drawn.count >= 2 { glow(layer, curve(drawn, rect: rect), colour: colour, width: width, fade: fade) }
            } else {
                glow(layer, curve(whole, rect: rect), colour: colour, width: width, fade: fade)
            }
        }
    }

    /// The plane line, as the same fine white dots: from the ball up through the elbows at
    /// address. A small ring shows where the ball is taken to be: dotted when that is an
    /// estimate, solid when the golfer marked it.
    static func drawPlaneLine(_ context: GraphicsContext, plane: SwingTrace.Plane, rect: CGRect) {
        var layer = context
        layer.clip(to: Path(rect))
        let from = map(CGPoint(x: plane.line.x1, y: plane.line.y1), rect)
        let to = map(CGPoint(x: plane.line.x2, y: plane.line.y2), rect)
        var path = Path()
        path.move(to: from)
        path.addLine(to: to)
        layer.stroke(path, with: .color(.black.opacity(0.3)), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 7]))
        layer.stroke(path, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [0.1, 7]))
        let radius = max(5, min(rect.width, rect.height) * 0.014)
        let ring = Path(ellipseIn: CGRect(x: from.x - radius, y: from.y - radius, width: radius * 2, height: radius * 2))
        if plane.ball.isExact {
            layer.stroke(ring, with: .color(.white.opacity(0.95)), lineWidth: 2)
        } else {
            layer.stroke(ring, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 5]))
        }
    }

    /// The marks frozen at address, as fine white dots: a box at the head, a line behind the
    /// backside (or outside the trail hip, face-on) and the line of the spine.
    static func drawMarks(_ context: GraphicsContext, trace: SwingTrace, rect: CGRect) {
        var layer = context
        layer.clip(to: Path(rect))
        func point(_ x: Double, _ y: Double) -> CGPoint { map(CGPoint(x: x, y: y), rect) }
        func dotted(_ path: Path, opacity: Double) {
            // A dark edge first, so the dots still show against a pale sky or a white shirt.
            layer.stroke(path, with: .color(.black.opacity(0.35 * opacity)),
                         style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 7]))
            layer.stroke(path, with: .color(.white.opacity(opacity)),
                         style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [0.1, 7]))
        }
        if let spine = trace.spineLine {
            var path = Path()
            path.move(to: point(spine.x1, spine.y1))
            path.addLine(to: point(spine.x2, spine.y2))
            dotted(path, opacity: 0.55)
        }
        if let hips = trace.hipLine {
            var path = Path()
            path.move(to: point(hips.x1, hips.y1))
            path.addLine(to: point(hips.x2, hips.y2))
            dotted(path, opacity: 0.95)
        }
        if let box = trace.headBox {
            // Four corners, not a closed box, so the face stays clear.
            let left = box.x, right = box.x + box.width, top = box.y, bottom = box.y + box.height
            let armX = box.width * 0.32, armY = box.height * 0.32
            var path = Path()
            for (cornerX, cornerY, towardX, towardY) in [(left, top, 1.0, 1.0), (right, top, -1.0, 1.0),
                                                         (left, bottom, 1.0, -1.0), (right, bottom, -1.0, -1.0)] {
                path.move(to: point(cornerX + towardX * armX, cornerY))
                path.addLine(to: point(cornerX, cornerY))
                path.addLine(to: point(cornerX, cornerY + towardY * armY))
            }
            dotted(path, opacity: 0.95)
        }
    }
}

/// Which colour is which part of the swing, and what the line follows.
struct TraceLegend: View {
    let source: SwingTrace.Source

    var body: some View {
        HStack(spacing: 8) {
            ForEach(SwingTrace.Part.allCases, id: \.rawValue) { part in
                HStack(spacing: 4) {
                    Circle().fill(TraceStyle.colour(part)).frame(width: 7, height: 7)
                    Text(TraceStyle.name(part))
                }
            }
            Text("· \(source.name)").foregroundStyle(.white.opacity(0.7))
        }
        .font(.caption2.bold())
        .foregroundStyle(.white)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(.black.opacity(0.55), in: Capsule())
    }
}

// MARK: - Trace picture

/// One still of the golfer at address with the whole swing drawn on it, to keep or share.
struct TracePoster: View {
    let picture: UIImage?
    let trace: SwingTrace
    /// Drawn only when there is no picture (a swing whose video was removed), so the line has a body to belong to.
    let skeleton: PoseFrame?
    var showPlane = true
    let size: CGSize
    let caption: String

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if let picture {
                    Image(uiImage: picture).resizable()
                }
                Canvas { context, canvas in
                    let rect = CGRect(origin: .zero, size: canvas)
                    if picture == nil, let skeleton {
                        var copy = context
                        OverlayRenderer.drawSkeleton(&copy, frame: skeleton, rect: rect)
                    }
                    OverlayRenderer.drawMarks(context, trace: trace, rect: rect)
                    if showPlane, let plane = trace.plane {
                        OverlayRenderer.drawPlaneLine(context, plane: plane, rect: rect)
                    }
                    OverlayRenderer.drawTrace(context, trace: trace, upTo: nil, rect: rect)
                }
            }
            .frame(width: size.width, height: size.height)

            HStack {
                TraceLegend(source: trace.source)
                Spacer(minLength: 8)
                Text(caption).font(.caption2.bold()).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(width: size.width)
            .background(Color(red: 0.043, green: 0.051, blue: 0.059))
        }
    }
}

enum TracePicture {
    /// Nil when no full swing was found in the clip, so there is no line to draw.
    @MainActor
    static func make(swing: Swing) async -> UIImage? {
        guard let metrics = swing.metrics, let track = swing.decodePoseTrack(),
              let trace = SwingTrace.make(track: track, metrics: metrics, faceOn: swing.isFaceOn,
                                          club: swing.decodeClubTrack(), clubName: swing.club,
                                          ball: SwingTrace.markedBall(in: swing.drawings)) else { return nil }
        // The picture carries the plane line unless it is switched off on the swing screen.
        let showPlane = UserDefaults.standard.object(forKey: "overlayPlane") as? Bool ?? true
        let address = metrics.addressTime ?? 0

        var picture: UIImage?
        if swing.hasVideo {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: swing.videoURL))
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            generator.maximumSize = CGSize(width: 1080, height: 1920)
            if let result = try? await generator.image(at: CMTime(seconds: max(0, address), preferredTimescale: 600)) {
                picture = UIImage(cgImage: result.image)
            }
        }
        // 540 points wide, drawn at twice that in pixels.
        let aspect = picture.map { $0.size.width / max(1, $0.size.height) } ?? CGFloat(track.aspect > 0 ? track.aspect : 0.5625)
        let size = CGSize(width: 540, height: (540 / aspect).rounded())
        let poster = TracePoster(picture: picture, trace: trace, skeleton: track.frame(nearest: address), showPlane: showPlane, size: size,
                                 caption: "\(swing.club) · SwingLab")
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 2
        let image = renderer.uiImage
        Diagnostics.note("Trace picture: \(image == nil ? "not made" : "made"), line follows the \(trace.source.name.lowercased()), still from the clip \(picture == nil ? "missing" : "found"), plane line \(trace.plane.map { "from a ball that was \($0.ball.source.rawValue)" } ?? "none")")
        return image
    }
}

struct TraceSheet: View {
    let swing: Swing
    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    VStack(spacing: 16) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text("The line follows your hands, or the club head on a swing where the app found the head itself. It is there to look at and to compare with your own swings, not a grade.")
                            .font(.caption).foregroundStyle(Theme.secondaryText)
                        ShareLink(item: Image(uiImage: image),
                                  preview: SharePreview("Swing trace", image: Image(uiImage: image))) {
                            Label("Share or save", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                } else if failed {
                    ContentUnavailableView("No trace available",
                                           systemImage: "scribble",
                                           description: Text("This needs a clip where the app found address, top and impact."))
                } else {
                    ProgressView("Drawing the trace…")
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Swing trace")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .task {
            let result = await TracePicture.make(swing: swing)
            image = result
            failed = result == nil
        }
    }
}
