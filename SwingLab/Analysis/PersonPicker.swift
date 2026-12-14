import Foundation

/// Everybody the body tracker saw in one frame of video.
struct CrowdFrame: Sendable {
    var t: Double                           // seconds from the start of the video
    var bodies: [[String: JointPoint]]      // one entry per person, keyed by Joint.rawValue
}

/// Chooses which of the people in a video is the golfer.
///
/// The tracker reports every person it sees: the golfer, but also a playing partner, a caddie or
/// somebody in the next bay, and any of them can be the biggest body in the picture. So instead of
/// taking the biggest in each frame, people are followed through the whole clip and the golfer is
/// the one whose hands go from hip height to shoulder height and back. If nobody swings, the
/// biggest person who is there for most of the clip is used. Standing near the middle of the
/// picture counts as well as size, because a neighbour at the range is as big as the golfer.
///
/// The tracker also loses people for a moment, or reports one person as two bodies in a frame,
/// and the same golfer then carries on under a second entry with half a swing in each. Entries
/// that stand in the same place and are hardly ever seen in the same frame are joined into one.
///
/// Pure maths, so it is tested on simulated crowds and measured on the reference swings.
enum PersonPicker {

    /// Hands this far above the hips, in torso lengths, count as "up" (a backswing or follow-through).
    static let handsUp = 0.7
    /// Hands no higher than this above the hips count as "down" (address or impact).
    static let handsDown = 0.35

    private struct Body {
        var cx: Double          // centre, with x scaled so distances are true
        var cy: Double
        var height: Double
        var handHeight: Double? // hands above the hips, in torso lengths
    }

    private struct Person {
        var cx: Double
        var cy: Double
        var height: Double
        var members: [(frame: Int, body: Int, seen: Body)] = []

        var typicalHeight: Double { middle(members.map { $0.seen.height }) }
        var place: (x: Double, y: Double) { (middle(members.map { $0.seen.cx }), middle(members.map { $0.seen.cy })) }
        /// Hands seen both up and down: this person swings.
        var swings: Bool {
            var up = 0, down = 0
            for member in members {
                guard let h = member.seen.handHeight else { continue }
                if h >= PersonPicker.handsUp { up += 1 }
                if h <= PersonPicker.handsDown { down += 1 }
            }
            return up >= 3 && down >= 3
        }
    }

    private static func middle(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }

    /// Joins entries that are one person: the same place and size, and together in no more than
    /// a tenth of the frames of the one seen less. Nearest pairs are joined first.
    private static func joined(_ people: [Person]) -> [Person] {
        var people = people.filter { !$0.members.isEmpty }
        while true {
            var best: (distance: Double, a: Int, b: Int)?
            let places = people.map { $0.place }
            let heights = people.map { $0.typicalHeight }
            let frames = people.map { Set($0.members.map { $0.frame }) }
            for a in people.indices {
                for b in people.indices where b > a {
                    let together = frames[a].intersection(frames[b]).count
                    let fewer = min(frames[a].count, frames[b].count)
                    guard Double(together) <= max(2, 0.1 * Double(fewer)), heights[b] > 0 else { continue }
                    let ratio = heights[a] / heights[b]
                    let d = ((places[a].x - places[b].x) * (places[a].x - places[b].x)
                             + (places[a].y - places[b].y) * (places[a].y - places[b].y)).squareRoot()
                    guard ratio > 0.5, ratio < 2, d <= 0.35 * max(heights[a], heights[b]) else { continue }
                    if d < (best?.distance ?? .infinity) { best = (d, a, b) }
                }
            }
            guard let pair = best else { return people }
            // Where both were seen in a frame, the one seen more often is kept.
            let keep = people[pair.a].members.count >= people[pair.b].members.count ? pair.a : pair.b
            let drop = keep == pair.a ? pair.b : pair.a
            let extra = people[drop].members.filter { !frames[keep].contains($0.frame) }
            people[keep].members = (people[keep].members + extra).sorted { $0.frame < $1.frame }
            people.remove(at: drop)
        }
    }

    private static func describe(_ joints: [String: JointPoint], aspect: Double) -> Body? {
        func pt(_ j: Joint, _ minConfidence: Double = 0.15) -> (x: Double, y: Double)? {
            guard let p = joints[j.rawValue], p.c >= minConfidence else { return nil }
            return (p.x * aspect, p.y)
        }
        func mid(_ a: (x: Double, y: Double)?, _ b: (x: Double, y: Double)?) -> (x: Double, y: Double)? {
            if let a, let b { return ((a.x + b.x) / 2, (a.y + b.y) / 2) }
            return a ?? b
        }
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for p in joints.values {
            minX = min(minX, p.x * aspect); maxX = max(maxX, p.x * aspect)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        guard maxY > minY else { return nil }
        let hips = mid(pt(.leftHip), pt(.rightHip)) ?? pt(.root)
        let shoulders = mid(pt(.leftShoulder), pt(.rightShoulder)) ?? pt(.neck)
        let hands = mid(pt(.leftWrist), pt(.rightWrist))
        var handHeight: Double?
        if let hips, let shoulders, let hands {
            let torso = ((shoulders.x - hips.x) * (shoulders.x - hips.x) + (shoulders.y - hips.y) * (shoulders.y - hips.y)).squareRoot()
            if torso > 0.15 * (maxY - minY) { handHeight = (hips.y - hands.y) / torso }
        }
        let centre = hips ?? ((minX + maxX) / 2, (minY + maxY) / 2)
        return Body(cx: centre.x, cy: centre.y, height: maxY - minY, handHeight: handHeight)
    }

    /// The golfer's joints in every frame they were seen, in time order.
    static func pick(_ frames: [CrowdFrame], aspect: Double) -> [PoseFrame] {
        var people: [Person] = []
        for (f, frame) in frames.enumerated() {
            let bodies = frame.bodies.map { describe($0, aspect: aspect) }
            // Pair each body with the person last seen nearest to it, closest pairs first.
            var pairs: [(distance: Double, person: Int, body: Int)] = []
            for (b, body) in bodies.enumerated() {
                guard let body else { continue }
                for (k, person) in people.enumerated() {
                    let d = ((body.cx - person.cx) * (body.cx - person.cx) + (body.cy - person.cy) * (body.cy - person.cy)).squareRoot()
                    let ratio = body.height / person.height
                    if d <= 0.5 * max(body.height, person.height), ratio > 0.5, ratio < 2 {
                        pairs.append((d, k, b))
                    }
                }
            }
            pairs.sort { $0.distance < $1.distance }
            var takenPeople = Set<Int>(), takenBodies = Set<Int>()
            var owner = [Int?](repeating: nil, count: bodies.count)
            for pair in pairs where !takenPeople.contains(pair.person) && !takenBodies.contains(pair.body) {
                takenPeople.insert(pair.person)
                takenBodies.insert(pair.body)
                owner[pair.body] = pair.person
            }
            for (b, body) in bodies.enumerated() {
                guard let body else { continue }
                let k: Int
                if let known = owner[b] {
                    k = known
                } else {
                    people.append(Person(cx: body.cx, cy: body.cy, height: body.height))
                    k = people.count - 1
                }
                people[k].cx = body.cx
                people[k].cy = body.cy
                // A person's size changes slowly; a half-seen body shouldn't shrink it at once.
                people[k].height = people[k].members.isEmpty ? body.height : 0.8 * people[k].height + 0.2 * body.height
                people[k].members.append((f, b, body))
            }
        }
        people = joined(people)

        var best: Int?
        var bestScore = -Double.infinity
        for (k, person) in people.enumerated() {
            let typical = person.typicalHeight
            let presence = Double(person.members.count) / Double(max(1, frames.count))
            // Size times how much of the clip they are in; anyone who swings beats anyone who doesn't.
            // Near the middle of the picture counts for more: that is where the setup guide puts
            // the golfer, and a neighbour in the next bay can be just as big and swing as well.
            let centred = max(0.25, 1 - 2 * abs(person.place.x / max(aspect, 0.01) - 0.5))
            var score = typical * presence * centred
            if person.swings { score += 100 }
            if score > bestScore {
                bestScore = score
                best = k
            }
        }
        guard let best else { return [] }
        return people[best].members.map { PoseFrame(t: frames[$0.frame].t, joints: frames[$0.frame].bodies[$0.body]) }
    }
}
