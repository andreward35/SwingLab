import SwiftUI
import AVFoundation

enum DrawTool: String, CaseIterable, Identifiable {
    case none, line, angle, plane, ball
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Off"
        case .line: return "Line"
        case .angle: return "Angle"
        case .plane: return "Plane"
        case .ball: return "Ball"
        }
    }
}

/// The video with the swing line, the marks frozen at address, the skeleton and your own drawings on top.
struct VideoStage: View {
    let controller: PlayerController
    var track: PoseTrack?
    var metrics: SwingMetrics?
    var leftHanded: Bool = false
    var showSkeleton: Bool = true
    var showReference: Bool = true
    var showTrace: Bool = false
    /// The plane line (down the line only). `clubName` helps place the ball when it isn't marked.
    var showPlane: Bool = false
    var clubName: String? = nil
    var club: ClubTrack? = nil
    var ball: BallTrack? = nil
    var showClub: Bool = false
    var faceOn: Bool = false
    @Binding var drawings: [Drawing]
    var tool: DrawTool = .none

    @State private var pendingAngle: [CGPoint] = []
    @State private var dragLine: [CGPoint] = []
    /// The swing line and marks, worked out once when the tracking, the club or the swing's moments change.
    @State private var trace: SwingTrace?

    /// Until the video's size is known (or when there is no video file at all), the tracking's
    /// own shape keeps the lines in proportion.
    private var pictureSize: CGSize {
        let size = controller.videoSize
        if size.width > 0, size.height > 0 { return size }
        if let aspect = track?.aspect, aspect > 0 { return CGSize(width: aspect, height: 1) }
        return size
    }

    private var traceKey: String {
        let marked = SwingTrace.markedBall(in: drawings)
        return "\(track?.frames.count ?? 0) \(club?.frames.count ?? 0) \(metrics?.addressTime ?? -1) \(metrics?.topTime ?? -1) \(metrics?.impactTime ?? -1) \(faceOn) \(clubName ?? "") \(marked?.x ?? -1) \(marked?.y ?? -1)"
    }

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            let size = pictureSize
            let rect = (size.width > 0 && size.height > 0 && geo.size.width > 0 && geo.size.height > 0)
                ? AVMakeRect(aspectRatio: size, insideRect: bounds) : bounds
            let time = controller.currentTime
            let frame = track?.frame(nearest: time)

            ZStack(alignment: .topLeading) {
                Color.black
                PlayerLayerView(player: controller.player)

                Canvas { context, _ in
                    if showReference, let trace {
                        OverlayRenderer.drawMarks(context, trace: trace, rect: rect)
                    }
                    if showPlane, let plane = trace?.plane {
                        OverlayRenderer.drawPlaneLine(context, plane: plane, rect: rect)
                    }
                    OverlayRenderer.drawPlane(&context, drawings: drawings, rect: rect)
                    if showTrace, let trace {
                        OverlayRenderer.drawTrace(context, trace: trace, upTo: time, rect: rect)
                    }
                    if showClub, let club {
                        // The head's path is drawn only when the head itself was found (the motion
                        // method's guess at it was wrong on real clips), and not a second time when
                        // the swing line already follows it. Otherwise only the shaft is added.
                        OverlayRenderer.drawClub(&context, club: club, from: metrics?.addressTime, upTo: time, rect: rect,
                                                 trail: club.headSeen == true && !(showTrace && trace?.source == .clubHead))
                    }
                    if let ball {
                        OverlayRenderer.drawBall(&context, ball: ball, upTo: time, rect: rect)
                    }
                    if showSkeleton, let frame, abs(frame.t - time) < 0.1 {
                        OverlayRenderer.drawSkeleton(&context, frame: frame, rect: rect)
                    }
                    OverlayRenderer.drawDrawings(&context, drawings: drawings, rect: rect)
                    if dragLine.count == 2 {
                        OverlayRenderer.drawDrawings(&context, drawings: [Drawing(kind: .line, points: dragLine)], rect: rect)
                    }
                    for p in pendingAngle {
                        let v = OverlayRenderer.map(p, rect)
                        context.fill(Path(ellipseIn: CGRect(x: v.x - 4, y: v.y - 4, width: 8, height: 8)), with: .color(.yellow))
                    }
                }
                .allowsHitTesting(false)

                Color.clear
                    .contentShape(Rectangle())
                    .gesture(drawGesture(rect))
                    .allowsHitTesting(tool != .none)

                if showSkeleton, let frame, let track, abs(frame.t - time) < 0.1,
                   let angle = SwingAnalyzer.spineAngle(frame: frame, aspect: track.aspect, leftHanded: leftHanded) {
                    Text("\(faceOn ? "Tilt" : "Spine") \(Int(angle.rounded()))°")
                        .font(.caption.monospacedDigit().bold())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(8)
                        .allowsHitTesting(false)
                }

                if showTrace, let trace {
                    TraceLegend(source: trace.source)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .allowsHitTesting(false)
                }
            }
        }
        .task(id: traceKey) {
            if let track, let metrics {
                trace = SwingTrace.make(track: track, metrics: metrics, faceOn: faceOn, club: club,
                                        clubName: clubName, ball: SwingTrace.markedBall(in: drawings))
            } else {
                trace = nil
            }
        }
        .onChange(of: tool) { _, _ in
            pendingAngle = []
            dragLine = []
        }
    }

    private func drawGesture(_ rect: CGRect) -> some Gesture {
        // A touch that starts in the black bars beside the video is not a mark on the picture.
        let picture = rect.insetBy(dx: -12, dy: -12)
        return DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard picture.contains(value.startLocation) else { return }
                if tool == .line || tool == .plane {
                    dragLine = [normalise(value.startLocation, rect), normalise(value.location, rect)]
                }
            }
            .onEnded { value in
                guard picture.contains(value.startLocation) else {
                    dragLine = []
                    return
                }
                switch tool {
                case .line:
                    let moved = hypot(value.location.x - value.startLocation.x, value.location.y - value.startLocation.y)
                    if moved > 8 {
                        drawings.append(Drawing(kind: .line, points: [normalise(value.startLocation, rect),
                                                                      normalise(value.location, rect)]))
                    }
                    dragLine = []
                case .plane:
                    let moved = hypot(value.location.x - value.startLocation.x, value.location.y - value.startLocation.y)
                    if moved > 8 {
                        drawings.removeAll { $0.kind == .plane }
                        drawings.append(Drawing(kind: .plane, points: [normalise(value.startLocation, rect),
                                                                       normalise(value.location, rect)]))
                    }
                    dragLine = []
                case .ball:
                    drawings.removeAll { $0.kind == .ball }
                    drawings.append(Drawing(kind: .ball, points: [normalise(value.location, rect)]))
                case .angle:
                    pendingAngle.append(normalise(value.location, rect))
                    if pendingAngle.count == 3 {
                        drawings.append(Drawing(kind: .angle, points: pendingAngle))
                        pendingAngle = []
                    }
                case .none:
                    break
                }
            }
    }

    private func normalise(_ p: CGPoint, _ rect: CGRect) -> CGPoint {
        guard rect.width > 0, rect.height > 0 else { return .zero }
        // Kept inside the picture: a line dragged out over the bars ends at the picture's edge.
        return CGPoint(x: min(1, max(0, (p.x - rect.minX) / rect.width)),
                       y: min(1, max(0, (p.y - rect.minY) / rect.height)))
    }
}

enum OverlayRenderer {
    static let bones: [(Joint, Joint)] = [
        (.neck, .leftShoulder), (.neck, .rightShoulder),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.nose, .neck)
    ]

    static func map(_ p: CGPoint, _ rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
    }

    private static func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
        if let a, let b { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        return a ?? b
    }

    static func drawSkeleton(_ context: inout GraphicsContext, frame: PoseFrame, rect: CGRect) {
        for (a, b) in bones {
            guard let pa = frame.point(a), let pb = frame.point(b) else { continue }
            var path = Path()
            path.move(to: map(pa, rect))
            path.addLine(to: map(pb, rect))
            context.stroke(path, with: .color(.green.opacity(0.9)), lineWidth: 2)
        }
        for joint in Joint.allCases {
            guard let p = frame.point(joint) else { continue }
            let v = map(p, rect)
            context.fill(Path(ellipseIn: CGRect(x: v.x - 3, y: v.y - 3, width: 6, height: 6)), with: .color(.white))
        }
        // Spine line, hips to shoulders.
        if let s = mid(frame.point(.leftShoulder), frame.point(.rightShoulder)) ?? frame.point(.neck),
           let h = mid(frame.point(.leftHip), frame.point(.rightHip)) ?? frame.point(.root) {
            var path = Path()
            path.move(to: map(h, rect))
            path.addLine(to: map(s, rect))
            context.stroke(path, with: .color(.cyan), lineWidth: 3)
        }
    }

    /// A line extended right across the video.
    private static func strokeExtended(_ context: GraphicsContext, from a: CGPoint, through b: CGPoint,
                                       rect: CGRect, color: Color) {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = max(0.001, hypot(dx, dy))
        let ux = dx / len * 4000
        let uy = dy / len * 4000
        var path = Path()
        path.move(to: CGPoint(x: a.x - ux, y: a.y - uy))
        path.addLine(to: CGPoint(x: a.x + ux, y: a.y + uy))
        var clipped = context
        clipped.clip(to: Path(rect))
        clipped.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, dash: [10, 5]))
    }

    /// The shaft line you drew at address, carried right across the picture. Its club-head end
    /// is where the dotted plane line starts (`drawPlaneLine`).
    static func drawPlane(_ context: inout GraphicsContext, drawings: [Drawing], rect: CGRect) {
        guard let plane = drawings.first(where: { $0.kind == .plane }), plane.points.count == 2 else { return }
        let a = map(plane.points[0], rect)
        let b = map(plane.points[1], rect)
        strokeExtended(context, from: a, through: b, rect: rect, color: .pink)
    }

    /// The tracked shaft at `time` (yellow) and the path the clubhead has taken so far (white).
    static func drawClub(_ context: inout GraphicsContext, club: ClubTrack, from start: Double?,
                         upTo time: Double, rect: CGRect, trail showTrail: Bool = true) {
        var clipped = context
        clipped.clip(to: Path(rect))
        if showTrail {
            var trail = Path()
            var started = false
            for f in club.frames where f.t >= (start ?? 0) && f.t <= time && f.conf >= 0.3 {
                let v = map(club.tip(f), rect)
                if started { trail.addLine(to: v) } else { trail.move(to: v); started = true }
            }
            clipped.stroke(trail, with: .color(.white.opacity(0.8)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }

        if let f = club.frame(nearest: time), abs(f.t - time) < 0.06, f.conf >= 0.2 {
            var shaft = Path()
            shaft.move(to: map(CGPoint(x: f.hx, y: f.hy), rect))
            shaft.addLine(to: map(club.tip(f), rect))
            clipped.stroke(shaft, with: .color(.yellow), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }

    /// The ball's flight so far.
    static func drawBall(_ context: inout GraphicsContext, ball: BallTrack, upTo time: Double, rect: CGRect) {
        var path = Path()
        var started = false
        for p in ball.points where p.t <= time {
            let v = map(CGPoint(x: p.x, y: p.y), rect)
            if started { path.addLine(to: v) } else { path.move(to: v); started = true }
        }
        context.stroke(path, with: .color(.red), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    static func drawDrawings(_ context: inout GraphicsContext, drawings: [Drawing], rect: CGRect) {
        for d in drawings {
            let pts = d.points.map { map($0, rect) }
            switch d.kind {
            case .plane:
                continue        // drawn by drawPlane
            case .ball:
                guard let p = pts.first else { continue }
                context.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)),
                               with: .color(.red), lineWidth: 2)
            case .line:
                guard pts.count == 2 else { continue }
                var path = Path()
                path.move(to: pts[0])
                path.addLine(to: pts[1])
                context.stroke(path, with: .color(.red), lineWidth: 2.5)
            case .angle:
                guard pts.count == 3 else { continue }
                var path = Path()
                path.move(to: pts[0])
                path.addLine(to: pts[1])
                path.addLine(to: pts[2])
                context.stroke(path, with: .color(.orange), lineWidth: 2.5)
                let v1 = CGPoint(x: pts[0].x - pts[1].x, y: pts[0].y - pts[1].y)
                let v2 = CGPoint(x: pts[2].x - pts[1].x, y: pts[2].y - pts[1].y)
                let denom = max(0.0001, hypot(v1.x, v1.y) * hypot(v2.x, v2.y))
                let cosv = max(-1, min(1, (v1.x * v2.x + v1.y * v2.y) / denom))
                let degrees = Int((acos(cosv) * 180 / .pi).rounded())
                context.draw(Text("\(degrees)°").font(.callout.bold()).foregroundColor(.orange),
                             at: CGPoint(x: pts[1].x + 22, y: pts[1].y - 16))
            }
        }
    }
}
