import Foundation

/// One line of the after-swing scorecard.
struct ScoreRow: Identifiable {
    var id: String { name }
    var name: String
    var value: String           // "3%"
    var spokenValue: String     // "3 percent"
    var severity: Severity
    var headline: String        // short verdict; also what gets spoken
    var note: String            // what the number means and the goal
}

/// How advice is framed. A review of the published research (Docs/evidence-review.md) found no
/// drill here that has been tested and no measured link from a body movement to a ball flight,
/// so nothing is worded as a proven cause or a proven fix.
enum Advice {
    static func drill(_ text: String) -> String { "A drill coaches commonly use for this: " + text }
}

/// What the golfer has chosen to work on. The scorecard, the voice and the home screen follow it.
enum FocusArea: String, CaseIterable, Identifiable {
    case auto, earlyExtension, posture, head, tempo, sway, weightShift, overTheTop, clubPlane

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automatic (what's off most often)"
        case .earlyExtension: return "Early extension"
        case .posture: return "Posture through impact"
        case .head: return "Head movement"
        case .tempo: return "Tempo"
        case .sway: return "Sway (face-on)"
        case .weightShift: return "Hips toward the target (face-on)"
        case .overTheTop: return "Over the top"
        case .clubPlane: return "Club plane (experimental)"
        }
    }

    /// The scorecard line for this area, or nil if this swing has no reading for it.
    func row(_ m: SwingMetrics) -> ScoreRow? {
        func pct(_ v: Double) -> (String, String) {
            (String(format: "%.0f%%", v), String(format: "%.0f percent", v))
        }
        func deg(_ v: Double) -> (String, String) {
            let spoken = String(format: "%@%.0f degrees", v < 0 ? "minus " : "", abs(v))
            return (String(format: "%+.0f°", v), spoken)
        }
        switch self {
        case .auto:
            return nil
        case .earlyExtension:
            guard let v = m.hipDriftPct else { return nil }
            let s = Reference.hipsTowardBall.severity(v)
            let head = s == .good ? "Hips stayed back" : (s == .watch ? "Hips crept toward the ball" : "Hips moved toward the ball")
            let (text, spoken) = pct(max(0, v))
            return ScoreRow(name: "Hips toward ball", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Hip movement toward the ball by impact. Tour players are nearly always under 12%.")
        case .posture:
            guard let v = m.postureChange else { return nil }
            let s = Reference.postureChange.severity(v)
            // Each headline has to make sense said by itself ("Also, …"), so it names what came up.
            let head = s == .good ? "Posture held" : (s == .watch ? "Chest came up a little" : "Chest came up through impact")
            let (text, spoken) = deg(v)
            return ScoreRow(name: "Posture", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Seen from behind the ball: how much more upright the line from hips to shoulders is at impact than at address. Tour players come up about 3° and rarely more than 11°.")
        case .head:
            guard let v = m.headMoveImpactPct else { return nil }
            let (s, issue) = Reference.head(travel: v, rise: m.filmedFaceOn ? nil : m.headRisePct)
            let head: String
            switch issue {
            case .none: head = "Head in the tour range"
            case .lifting: head = s == .fault ? "Head lifted" : "Head came up a little"
            case .travelling: head = "Head travelled a long way"
            case .dropping: head = "Head sank a long way"
            }
            let (text, spoken) = pct(v)
            return ScoreRow(name: "Head", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Head travel from address to impact. Tour players average 21%, mostly from sinking a little, so a moving head is normal. Lifting is what they almost never do.")
        case .tempo:
            guard let v = m.tempoRatio else { return nil }
            // Never marked down against the professionals: a quick or slow tempo is described,
            // and judged only against the golfer's own usual (PersonalBaseline, SessionSummary).
            let inside = Reference.tempo.severity(v) == .good
            let head = inside ? "Tempo in the tour range" : (v < Reference.tempo.typical ? "Quicker than tour tempo" : "Slower than tour tempo")
            return ScoreRow(name: "Tempo", value: String(format: "%.1f : 1", v),
                            spokenValue: String(format: "%.1f to 1", v), severity: .good, headline: head,
                            note: "Backswing time against downswing time. Tour players average 3.3 : 1 and nearly all sit between 2.4 and 5.5. That is a yardstick, not a target: your tempo is compared with your own usual.")
        case .sway:
            guard let v = m.swayPct else { return nil }
            let s = Reference.sway.severity(v)
            let head = s == .good ? "Stayed centred" : (s == .watch ? "Some sway" : "Swayed off the ball")
            let (text, spoken) = pct(max(0, v))
            return ScoreRow(name: "Sway", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Hips sliding away from the target in the backswing. Tour players average 6% and are nearly always under 18%.")
        case .weightShift:
            guard let v = m.hipShiftImpactPct else { return nil }
            let s = Reference.hipShiftAtImpact.severity(v)
            let (text, spoken) = pct(v)
            // About the hips, never "weight": a camera cannot see weight, and good players
            // differ in how far they move. Something to watch at most.
            return ScoreRow(name: "Hips to target", value: text, spokenValue: spoken, severity: s,
                            headline: s == .good ? "Hips moved toward the target" : "Hips behind their start",
                            note: "How far your hips have moved toward the target by impact. Tour players average 15% and are almost never behind where they started. The camera sees hips, not weight.")
        case .overTheTop:
            guard let v = m.handPathShiftPct else { return nil }
            let s = Reference.handPathOutside.severity(v)
            let spoken = String(format: "%.0f percent %@", abs(v), v < 0 ? "inside" : "outside")
            return ScoreRow(name: "Hand path", value: String(format: "%+.0f%%", v), spokenValue: spoken, severity: s,
                            headline: s == .good ? "Hands came down on path" : "Hands came down outside",
                            note: "How far your hands come down outside (+) the path they went back on. Tour players average 9% and are nearly always under 40%. The hands are only a rough guide to the club. One swing can read 10 either way, so judge it over several.")
        case .clubPlane:
            guard let v = m.shaftSteepeningDeg else { return nil }
            // Shown, not judged: no professional range exists for it yet.
            let s = Reference.clubSteepening.severity(v)
            let head = v > 3 ? "Club steeper coming down" : (v < -3 ? "Club shallower coming down" : "Club on a similar plane")
            let (text, spoken) = deg(v)
            return ScoreRow(name: "Club coming down", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Shaft steeper (+) or shallower (−) coming down than going back, with the hands at the same height. Experimental, and shown without a verdict: there is no tour range for it yet.")
        }
    }

    static let measured: [FocusArea] = [.earlyExtension, .posture, .head, .tempo, .sway, .weightShift, .overTheTop, .clubPlane]

    /// Whether this swing was outside the professionals' range in this area. The scorecard's
    /// own verdict, except for tempo, which the scorecard never marks down: a session still
    /// counts the swings outside the tour range, to tell a tempo that kept changing from one
    /// that is the golfer's own.
    func outsideRange(_ m: SwingMetrics) -> Severity? {
        if self == .tempo { return m.tempoRatio.map { Reference.tempo.severity($0) } }
        return row(m)?.severity
    }

    /// For Automatic: the area flagged most often in recent swings (faults count double).
    static func mostCommonFault(in recent: [SwingMetrics]) -> FocusArea {
        var best = FocusArea.earlyExtension
        var bestScore = 0
        for area in measured {
            var score = 0
            for m in recent {
                switch area.row(m)?.severity {
                case .fault?: score += 2
                case .watch?: score += 1
                default: break
                }
            }
            if score > bestScore { bestScore = score; best = area }
        }
        return bestScore > 0 ? best : .tempo
    }

    func resolved(recent: [SwingMetrics]) -> FocusArea {
        self == .auto ? Self.mostCommonFault(in: recent) : self
    }
}

/// A spot on a swing's timeline where something the scorecard remarks on can be seen.
struct TimelineMark: Identifiable, Equatable {
    var id: String { name }
    var time: Double
    var name: String            // the scorecard line's name: "Posture"
    var headline: String        // its short verdict
    var severity: Severity
}

extension FocusArea {
    /// The moment in the swing where this area's reading shows: what to look at in the video.
    /// Tempo is the whole swing, so it has none.
    func moment(_ m: SwingMetrics) -> Double? {
        switch self {
        case .auto, .tempo:
            return nil
        case .sway:
            return m.topTime
        case .earlyExtension, .posture, .head, .weightShift:
            return m.impactTime
        case .overTheTop, .clubPlane:
            // Read with the hands at the same height going back and coming down: mid-downswing.
            guard let top = m.topTime, let impact = m.impactTime else { return nil }
            return (top + impact) / 2
        }
    }
}

extension SwingMetrics {
    /// Where to look in the video for each scorecard line that is off, in the order they
    /// happen. Lines that are in range get no mark: the timeline shows what to look at.
    func timelineMarks() -> [TimelineMark] {
        var marks: [TimelineMark] = []
        for area in FocusArea.measured {
            guard let row = area.row(self), row.severity != .good, let time = area.moment(self) else { continue }
            marks.append(TimelineMark(time: time, name: row.name, headline: row.headline, severity: row.severity))
        }
        return marks.sorted { $0.time < $1.time }
    }

    /// The big verdict on the focus area, then the other areas this swing has readings for.
    func scorecard(focus: FocusArea) -> (headline: ScoreRow?, rows: [ScoreRow]) {
        let headline = focus.row(self)
        let rows = FocusArea.measured.filter { $0 != focus }.compactMap { $0.row(self) }
        return (headline, rows)
    }

    /// What the phone says after a swing: the focus verdict, then at most one other thing that's off.
    func spokenSummary(focus: FocusArea) -> String {
        guard tempoRatio != nil else { return "No full swing found." }
        let card = scorecard(focus: focus)
        var parts: [String] = []
        if ballStruck == false { parts.append("Practice swing.") }
        if let h = card.headline {
            parts.append("\(h.headline). \(h.spokenValue).")
        }
        if let other = card.rows.first(where: { $0.severity == .fault }) ?? card.rows.first(where: { $0.severity == .watch }) {
            parts.append("Also, \(other.headline.lowercased()).")
        } else if card.headline?.severity == .good {
            parts.append("Everything else looks good.")
        }
        return parts.joined(separator: " ")
    }
}
