import Foundation
import CoreGraphics

/// EXPERIMENTAL. Finds the club shaft without a trained model.
///
/// Idea: the shaft is a thin straight thing that starts at the hands and moves fast.
/// For each frame we compare it with the frames just before and after ("three-frame
/// difference"), which lights up whatever moved. We then test 180 directions out from the
/// hands and score how much motion lies along each one, ignoring the golfer's own body.
/// Finally a smoothing pass picks the sequence of directions that is both well supported
/// and doesn't jump around.
///
/// Known weak spots: a club that is still (address, the pause at the top), busy backgrounds,
/// other people moving behind you, low light, and heavy motion blur at 30 fps.
enum ClubTracker {

    private struct Row {
        var t: Double
        var hands: CGPoint?         // normalised
        var torso: Double
        var scores: [Float]
        var extents: [Float]
    }

    private static let bins = 180               // 2° steps

    static func track(url: URL, pose: PoseTrack, metrics: SwingMetrics,
                      progress: (@Sendable (Double) -> Void)? = nil) async throws -> ClubTrack? {
        guard let address = metrics.addressTime, let impact = metrics.impactTime, impact > address else { return nil }

        // If the app has a trained clubhead detector, prefer it. Fall back to the motion-based
        // method below when there is no model or it found the club in too few frames.
        if let detector = ClubDetector.bundled(),
           let detected = try? await detector.track(url: url, pose: pose, metrics: metrics, progress: progress) {
            let swing = detected.frames.filter { $0.t >= address && $0.t <= impact }
            let expected = max(1, (impact - address) * 60)
            if Double(swing.filter { $0.conf >= 0.3 }.count) >= 0.5 * expected { return detected }
        }

        let pad = max(0.1, (impact - address) * 0.15)
        let aspect = pose.aspect

        // Typical torso length, used when a frame's own measurement is missing.
        let lengths = pose.frames.compactMap { torsoLength($0, aspect: aspect) }.sorted()
        guard lengths.count >= 5 else { return nil }
        let medianTorso = lengths[lengths.count / 2]

        var window: [LumaFrame] = []
        var mappers: [FrameMapper] = []
        var rows: [Row] = []

        try await LumaReader.read(url: url, from: address - pad, to: impact + pad, targetFPS: 60,
                                  progress: progress) { frame, mapper in
            window.append(frame)
            mappers.append(mapper)
            if window.count > 5 { window.removeFirst(); mappers.removeFirst() }
            guard window.count == 5 else { return true }
            rows.append(score(current: window[2], previous: window[0], next: window[4], mapper: mappers[2],
                              pose: pose, aspect: aspect, fallbackTorso: medianTorso))
            return true
        }
        guard rows.count >= 8 else { return nil }

        // Remove anything that shows up in the same direction most of the time (a flag, a
        // neighbour, the edge of the mat). A swinging club only passes through each direction
        // briefly. In simulation, without this step a steady distraction as strong as the club
        // captured the whole track.
        for b in 0..<bins {
            let column = rows.map { $0.scores[b] }.sorted()
            let median = column[column.count / 2]
            if median > 0 {
                for t in rows.indices { rows[t].scores[b] = max(0, rows[t].scores[b] - median) }
            }
        }

        // Smooth path through the direction scores (Viterbi).
        let peak = rows.flatMap { $0.scores }.max() ?? 0
        guard peak > 0.5 else { return nil }
        let n = bins
        let penalty: [Float] = (0...(n / 2)).map { Float($0) * 2 * 0.006 }
        var best = rows[0].scores.map { $0 / peak }
        var back = [[UInt8]](repeating: [UInt8](repeating: 0, count: n), count: rows.count)

        for t in 1..<rows.count {
            var next = [Float](repeating: 0, count: n)
            for j in 0..<n {
                var bestValue = -Float.infinity
                var bestIndex = 0
                for i in 0..<n {
                    var d = abs(i - j)
                    if d > n / 2 { d = n - d }
                    let v = best[i] - penalty[d]
                    if v > bestValue { bestValue = v; bestIndex = i }
                }
                next[j] = bestValue + rows[t].scores[j] / peak
                back[t][j] = UInt8(bestIndex)
            }
            best = next
        }

        var path = [Int](repeating: 0, count: rows.count)
        path[rows.count - 1] = best.indices.max { best[$0] < best[$1] } ?? 0
        if rows.count > 1 {
            for t in stride(from: rows.count - 1, to: 0, by: -1) {
                path[t - 1] = Int(back[t][path[t]])
            }
        }

        var frames: [ClubFrame] = []
        for (index, row) in rows.enumerated() {
            guard let hands = row.hands else { continue }
            let b = path[index]
            let conf = min(1, Double(row.scores[b]) / 8)
            frames.append(ClubFrame(t: row.t, hx: Double(hands.x), hy: Double(hands.y),
                                    angle: Double(b) * 2, length: Double(row.extents[b]), conf: conf))
        }

        // Steady the apparent club length with a running median.
        let raw = frames.map { $0.length }
        for i in frames.indices {
            let lo = max(0, i - 2)
            let hi = min(frames.count - 1, i + 2)
            let slice = raw[lo...hi].sorted()
            frames[i].length = slice[slice.count / 2]
        }
        return ClubTrack(aspect: aspect, frames: frames)
    }

    private static func torsoLength(_ frame: PoseFrame, aspect: Double) -> Double? {
        func pt(_ j: Joint) -> CGPoint? {
            guard let q = frame.point(j) else { return nil }
            return CGPoint(x: q.x * aspect, y: q.y)
        }
        func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
            if let a, let b { return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            return a ?? b
        }
        guard let s = mid(pt(.leftShoulder), pt(.rightShoulder)), let h = mid(pt(.leftHip), pt(.rightHip)) else { return nil }
        let d = Double(hypot(s.x - h.x, s.y - h.y))
        return d > 0.02 ? d : nil
    }

    /// Scores every direction out from the hands for one frame.
    private static func score(current: LumaFrame, previous: LumaFrame, next: LumaFrame, mapper: FrameMapper,
                              pose: PoseTrack, aspect: Double, fallbackTorso: Double) -> Row {
        var row = Row(t: current.t, hands: nil, torso: fallbackTorso,
                      scores: [Float](repeating: 0, count: bins),
                      extents: [Float](repeating: 0, count: bins))
        guard let frame = pose.frame(nearest: current.t), abs(frame.t - current.t) < 0.05 else { return row }
        let lw = frame.point(.leftWrist)
        let rw = frame.point(.rightWrist)
        let hands: CGPoint
        if let lw, let rw { hands = CGPoint(x: (lw.x + rw.x) / 2, y: (lw.y + rw.y) / 2) }
        else if let one = lw ?? rw { hands = one }
        else { return row }

        let L = torsoLength(frame, aspect: aspect) ?? fallbackTorso
        let mask = BodyMask(frame: frame, aspect: aspect, torso: L)
        row.hands = hands
        row.torso = L
        let hx = Double(hands.x) * aspect
        let hy = Double(hands.y)

        /// How much this spot changed versus both neighbours, or nil if off-screen or on the body.
        func evidence(_ x: Double, _ y: Double) -> Int? {
            let u = x / aspect
            guard mapper.inside(u: u, v: y), !mask.contains(CGPoint(x: x, y: y)) else { return nil }
            let (px, py) = mapper.pixel(u: u, v: y)
            let c = current.mean3(px, py)
            return min(abs(c - previous.mean3(px, py)), abs(c - next.mean3(px, py)))
        }

        let innerSteps = 28
        for b in 0..<bins {
            let theta = Double(b) * 2 * .pi / 180
            let dx = cos(theta)
            let dy = sin(theta)

            // Direction score: motion along the inner part of the shaft.
            var sum = 0
            for k in 0..<innerSteps {
                let r = (0.3 + 1.2 * Double(k) / Double(innerSteps - 1)) * L
                if let e = evidence(hx + dx * r, hy + dy * r) {
                    sum += max(0, min(e, 40) - 5)
                }
            }
            row.scores[b] = Float(sum) / Float(innerSteps)

            // Apparent length: keep walking outward until the motion stops.
            var reach = 1.2
            var gap = 0
            var r = 1.0
            while r <= 2.8 {
                if let e = evidence(hx + dx * r * L, hy + dy * r * L), e > 8 {
                    reach = max(reach, r)
                    gap = 0
                } else {
                    gap += 1
                    if gap > 4 { break }
                }
                r += 0.05
            }
            row.extents[b] = Float(reach * L)
        }
        return row
    }
}
