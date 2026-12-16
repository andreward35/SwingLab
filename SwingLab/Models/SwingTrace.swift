import Foundation
#if canImport(CoreGraphics)
import CoreGraphics      // not on the Linux machines that run the checks; Foundation has the same types there
#endif

/// The swing as one line, with the marks a golfer watches it against.
///
/// The line is the path of the hands (the middle of the two wrists), smoothed, in three parts:
/// going back, coming down, and through the ball to the finish. When the club head itself was
/// found in the pictures on this swing (`ClubTrack.headSeen`, which needs the trained detector)
/// it is the path of the club head instead. The hands are only a rough guide to the club: the
/// same shape, smaller.
///
/// The marks are frozen where the golfer stood at address: a box at the head, a line behind
/// the backside (down the line) or outside the trail hip (face-on), and the line of the spine.
/// They are the pictures of what the app measures: head lifting, hips toward the ball, sway and
/// posture. Down the line there is also the plane line coaches draw: from the ball up through
/// the elbows. Nothing here judges the swing line: it is to look at, and to compare with your own.
///
/// Pure arithmetic on tracked joints, so it is tested without any video. All positions are
/// fractions of the upright picture, origin top-left, as the joints are.
struct SwingTrace: Sendable {
    enum Part: Int, CaseIterable, Sendable { case back, down, through }
    enum Source: String, Sendable {
        case hands, clubHead
        var name: String { self == .hands ? "Hands" : "Club head" }
    }

    struct Point: Sendable, Equatable {
        var t: Double
        var x: Double
        var y: Double
    }
    struct Box: Sendable, Equatable {
        var x: Double, y: Double, width: Double, height: Double      // x, y: top-left corner
        func contains(x px: Double, y py: Double) -> Bool {
            px >= x && px <= x + width && py >= y && py <= y + height
        }
    }
    struct Segment: Sendable, Equatable {
        var x1: Double, y1: Double, x2: Double, y2: Double
    }
    /// Where the ball is at address, and how the app knows: the golfer drew the club or tapped
    /// the ball (exact), the club was tracked (experimental), or it is worked out from how the
    /// golfer stands (an estimate).
    struct Ball: Sendable, Equatable {
        enum Source: String, Sendable { case drawn, tapped, club, estimated }
        var x: Double
        var y: Double
        var source: Source
        var isExact: Bool { source == .drawn || source == .tapped }
    }
    /// The plane line: from the ball up through the elbows at address and on past the head.
    struct Plane: Sendable, Equatable {
        var ball: Ball
        var line: Segment
    }

    var source: Source
    var back: [Point]
    var down: [Point]
    var through: [Point]
    var headBox: Box?
    var hipLine: Segment?
    var spineLine: Segment?
    /// Down the line only.
    var plane: Plane?

    func points(_ part: Part) -> [Point] {
        switch part {
        case .back: return back
        case .down: return down
        case .through: return through
        }
    }

    /// When the line starts and ends.
    var start: Double? { back.first?.t }
    var end: Double? { (through.last ?? down.last ?? back.last)?.t }

    /// The part of the line drawn by `time`, ending exactly there (so it grows smoothly while a
    /// clip plays, whatever the gap between tracked pictures).
    func points(_ part: Part, upTo time: Double) -> [Point] {
        let all = points(part)
        guard let first = all.first, time > first.t else { return [] }
        guard let next = all.firstIndex(where: { $0.t > time }) else { return all }
        var drawn = Array(all[..<next])
        let a = all[next - 1], b = all[next]
        let share = (time - a.t) / max(1e-9, b.t - a.t)
        drawn.append(Point(t: time, x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share))
        return drawn
    }

    // MARK: Making one

    /// How well the club head must have been followed before it is drawn instead of the hands:
    /// found in this share of the tracked pictures from address to impact, with no hole longer
    /// than this share of that time. Only a club whose head was seen counts at all: on the
    /// first real phone clips the motion method passed these tests on every swing while its
    /// guess at the head stopped short of the club and drew a line full of kinks.
    static let clubSeenShare = 0.7
    static let clubLongestGap = 0.25
    static let clubConfidence = 0.3

    /// Each point is averaged with its neighbours inside this many seconds either side, nearer
    /// ones counting more. Enough to take the tracker's jitter out of the line without rounding
    /// off the turn at the top.
    static let smoothingWindow = 0.05

    /// Nil when no full swing was found. `faceOn` decides which hip mark is drawn. `clubName`
    /// (as the swing is filed: "Driver", "7 Iron") and `ball` (a spot the golfer marked) place
    /// the plane line; without them the ball's spot is estimated.
    static func make(track: PoseTrack, metrics: SwingMetrics, faceOn: Bool, club: ClubTrack? = nil,
                     clubName: String? = nil, ball: Ball? = nil) -> SwingTrace? {
        guard let address = metrics.addressTime, let top = metrics.topTime, let impact = metrics.impactTime,
              address < top, top < impact else { return nil }
        // Through the ball to the finish; without one, about as long again as back and down.
        let lastTracked = track.frames.last?.t ?? impact
        let finish = min(lastTracked, max(impact, metrics.finishTime ?? (impact + (impact - top) * 2.5)))

        var source = Source.hands
        var samples: [Point] = []
        if let club, let head = clubHead(club, address: address, impact: impact, finish: finish) {
            source = .clubHead
            samples = head
        } else {
            for frame in track.frames where frame.t >= address && frame.t <= finish {
                guard let hands = middle(frame.point(.leftWrist), frame.point(.rightWrist)) else { continue }
                samples.append(Point(t: frame.t, x: Double(hands.x), y: Double(hands.y)))
            }
        }
        guard samples.count >= 4 else { return nil }
        let line = smoothed(samples)

        // Each part starts where the one before ended, so the three join without a gap.
        let back = line.filter { $0.t <= top }
        var down = line.filter { $0.t > top && $0.t <= impact }
        var through = line.filter { $0.t > impact }
        if let join = back.last, !down.isEmpty { down.insert(join, at: 0) }
        if let join = down.last ?? back.last, !through.isEmpty { through.insert(join, at: 0) }
        guard back.count >= 2, down.count >= 2 else { return nil }
        if through.count < 2 { through = [] }

        var trace = SwingTrace(source: source, back: back, down: down, through: through)
        if let frame = track.frame(nearest: address) {
            // Face-on the hands go back away from the target, which is the trail side. At the
            // top they are often hidden behind the head, so use the farthest they swung out.
            var swungOut = 0.0
            if faceOn, let start = middle(frame.point(.leftWrist), frame.point(.rightWrist)) {
                for f in track.frames where f.t >= address && f.t <= top {
                    guard let hands = middle(f.point(.leftWrist), f.point(.rightWrist)) else { continue }
                    let out = Double(hands.x - start.x)
                    if abs(out) > abs(swungOut) { swungOut = out }
                }
            }
            // A club head found confidently at address is where the ball is.
            var marked = ball
            if marked == nil, let club, club.headSeen == true, let still = club.frame(nearest: address),
               abs(still.t - address) < 0.1, still.conf >= 0.5 {
                let tip = club.tip(still)
                marked = Ball(x: Double(tip.x), y: Double(tip.y), source: .club)
            }
            trace.addMarks(frame: frame, aspect: track.aspect, faceOn: faceOn, swungOut: swungOut,
                           clubName: clubName, ball: marked)
        }
        return trace
    }

    /// The club head's path, or nil when the head was not seen or not followed well enough to trust.
    private static func clubHead(_ club: ClubTrack, address: Double, impact: Double, finish: Double) -> [Point]? {
        guard club.headSeen == true else { return nil }
        let swing = club.frames.filter { $0.t >= address && $0.t <= impact }
        let seen = swing.filter { $0.conf >= clubConfidence }
        guard swing.count >= 8, Double(seen.count) >= clubSeenShare * Double(swing.count) else { return nil }
        var longest = 0.0
        var last = address
        for frame in seen {
            longest = max(longest, frame.t - last)
            last = frame.t
        }
        longest = max(longest, impact - last)
        guard longest <= clubLongestGap * (impact - address) else { return nil }
        return club.frames.filter { $0.t >= address && $0.t <= finish && $0.conf >= clubConfidence }.map {
            let tip = club.tip($0)
            return Point(t: $0.t, x: Double(tip.x), y: Double(tip.y))
        }
    }

    private static func middle(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
        if let a, let b { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        return a ?? b
    }

    /// The ends stay where they are, so the line still starts at the hands and ends at the finish.
    static func smoothed(_ points: [Point]) -> [Point] {
        guard points.count > 2 else { return points }
        var out = points
        var from = 0
        for i in 1..<(points.count - 1) {
            let t = points[i].t
            while points[from].t < t - smoothingWindow { from += 1 }
            var sumX = 0.0, sumY = 0.0, sum = 0.0
            var j = from
            while j < points.count, points[j].t <= t + smoothingWindow {
                let weight = 1 - abs(points[j].t - t) / smoothingWindow
                if weight > 0 {
                    sumX += points[j].x * weight
                    sumY += points[j].y * weight
                    sum += weight
                }
                j += 1
            }
            if sum > 0 { out[i] = Point(t: t, x: sumX / sum, y: sumY / sum) }
        }
        return out
    }

    /// How far behind the middle of the hip joints the backside is, in torso lengths. The joints
    /// sit in the middle of the pelvis; the line belongs where the golfer's backside touches it
    /// at address. An estimate from body proportions, never checked against real video.
    static let backsideBehindHips = 0.22
    /// Side of the head box, in torso lengths.
    static let headBoxSide = 0.5

    /// The spot a golfer marked on the video: the club-head end of the shaft line they drew at
    /// address (the lower end), or failing that the ball they tapped.
    static func markedBall(in drawings: [Drawing]) -> Ball? {
        if let shaft = drawings.first(where: { $0.kind == .plane }), shaft.points.count == 2 {
            let head = shaft.points[0].y > shaft.points[1].y ? shaft.points[0] : shaft.points[1]
            return Ball(x: Double(head.x), y: Double(head.y), source: .drawn)
        }
        if let tap = drawings.first(where: { $0.kind == .ball })?.points.first {
            return Ball(x: Double(tap.x), y: Double(tap.y), source: .tapped)
        }
        return nil
    }

    /// How steeply the shaft leans at address seen down the line, in degrees up from the
    /// ground: flatter for the long clubs. Round figures as commonly taught, not measured here;
    /// four degrees either way moves the estimated ball about a seventh of a torso length.
    static func shaftAngle(club name: String?) -> Double {
        let club = (name ?? "").lowercased()
        if club.contains("driver") { return 48 }
        if club.contains("wood") || club.contains("fairway") { return 52 }
        if club.contains("hybrid") { return 55 }
        if club.contains("wedge") || ["pw", "gw", "sw", "lw"].contains(club) { return 63 }
        if club.contains("iron") {
            if let number = Int(club.prefix(while: { $0.isNumber })) { return number <= 5 ? 57 : 60 }
            return 59
        }
        return 58
    }
    /// The ground under the ball is this far below the ankle joints, in torso lengths.
    static let groundBelowAnkles = 0.12

    private mutating func addMarks(frame: PoseFrame, aspect: Double, faceOn: Bool, swungOut: Double,
                                   clubName: String?, ball marked: Ball?) {
        guard aspect > 0,
              let shoulders = Self.middle(frame.point(.leftShoulder), frame.point(.rightShoulder)) ?? frame.point(.neck),
              let hips = Self.middle(frame.point(.leftHip), frame.point(.rightHip)) ?? frame.point(.root) else { return }
        let sx = Double(shoulders.x), sy = Double(shoulders.y), hx = Double(hips.x), hy = Double(hips.y)
        // Torso length as a fraction of the picture's height; across the picture it is this
        // divided by the aspect, because positions are fractions of each side.
        let torso = (((sx - hx) * aspect) * ((sx - hx) * aspect) + (sy - hy) * (sy - hy)).squareRoot()
        guard torso > 0.02, hy > sy else { return }
        let across = torso / aspect

        spineLine = Segment(x1: hx, y1: hy, x2: sx + (sx - hx) * 0.35, y2: sy + (sy - hy) * 0.35)

        // Down the line the golfer bends toward the ball, so the shoulders show which side it is on.
        let lean = (sx - hx) * aspect
        let ballSide: Double? = faceOn || abs(lean) < 0.05 * torso ? nil : (lean > 0 ? 1 : -1)

        if let head = frame.point(.nose) ?? frame.point(.neck) {
            // The nose is at the front of the head, which down the line is the ball's side.
            let side = Self.headBoxSide * torso
            let centreX = Double(head.x) - (ballSide ?? 0) * 0.08 * across
            headBox = Box(x: centreX - side / aspect / 2, y: Double(head.y) - side * 0.55,
                          width: side / aspect, height: side)
        }

        let knees = Self.middle(frame.point(.leftKnee), frame.point(.rightKnee))
        let top = hy - 0.45 * torso
        let bottom = max(hy + 0.3 * torso, knees.map { Double($0.y) } ?? (hy + 0.6 * torso))
        if let ballSide {
            // Behind the backside: the far side of the hips from the ball.
            let x = hx - ballSide * Self.backsideBehindHips * across
            hipLine = Segment(x1: x, y1: top, x2: x, y2: bottom)

            // The plane line. The ball is where the golfer marked it; otherwise where the club
            // would meet the ground, running down from the hands at the lean that club has.
            var ball = marked
            if ball == nil, let hands = Self.middle(frame.point(.leftWrist), frame.point(.rightWrist)),
               let ankleY = [frame.point(.leftAnkle), frame.point(.rightAnkle)].compactMap({ $0.map { Double($0.y) } }).max() {
                let ground = ankleY + Self.groundBelowAnkles * torso
                let drop = ground - Double(hands.y)
                if drop > 0.3 * torso {
                    let reach = drop / tan(Self.shaftAngle(club: clubName) * .pi / 180)
                    ball = Ball(x: Double(hands.x) + ballSide * reach / aspect, y: ground, source: .estimated)
                }
            }
            if let ball, let elbows = Self.middle(frame.point(.leftElbow), frame.point(.rightElbow)),
               Double(elbows.y) < ball.y - 0.3 * torso {
                // On past the elbows to well above the shoulders, where the hands get to.
                let rise = ball.y - Double(elbows.y)
                let stretch = min(3, max(1.2, (ball.y - (sy - 1.1 * torso)) / rise))
                plane = Plane(ball: ball, line: Segment(x1: ball.x, y1: ball.y,
                                                        x2: ball.x + (Double(elbows.x) - ball.x) * stretch,
                                                        y2: ball.y - rise * stretch))
            }
        } else if faceOn, abs(swungOut) > 0.25 * across,
                  let left = frame.point(.leftHip), let right = frame.point(.rightHip) {
            // The line stands just outside the trail hip: hips that slide across it have swayed.
            let trail: Double = swungOut < 0 ? -1 : 1
            let outer = trail < 0 ? min(Double(left.x), Double(right.x)) : max(Double(left.x), Double(right.x))
            let x = outer + trail * 0.12 * across
            hipLine = Segment(x1: x, y1: top, x2: x, y2: bottom)
        }
    }
}
