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

/// What the golfer has chosen to work on. The scorecard, the voice and the home screen follow it.
enum FocusArea: String, CaseIterable, Identifiable {
    case auto, earlyExtension, posture, head, tempo, sway, weightShift, overTheTop, clubPlane

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Automatic (my most common fault)"
        case .earlyExtension: return "Early extension"
        case .posture: return "Holding posture"
        case .head: return "Steady head"
        case .tempo: return "Tempo"
        case .sway: return "Sway (face-on)"
        case .weightShift: return "Weight shift (face-on)"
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
            let head = s == .good ? "Posture held" : (s == .watch ? "Came up a little" : "Stood up through impact")
            let (text, spoken) = deg(v)
            return ScoreRow(name: "Posture", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Forward bend at impact compared with address. Tour players lose about 3° and rarely more than 11°.")
        case .head:
            guard let v = m.headMoveImpactPct else { return nil }
            let (s, issue) = Reference.head(travel: v, rise: m.filmedFaceOn ? nil : m.headRisePct)
            let head: String
            switch issue {
            case .none: head = "Head steady"
            case .lifting: head = s == .fault ? "Head lifted" : "Head came up a little"
            case .travelling: head = s == .fault ? "Head moved a lot" : "Some head movement"
            case .dropping: head = "Head dropped a long way"
            }
            let (text, spoken) = pct(v)
            return ScoreRow(name: "Head", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Head travel from address to impact. Tour players average 21%, mostly from sinking a little; lifting is what to avoid.")
        case .tempo:
            guard let v = m.tempoRatio else { return nil }
            let s = Reference.tempo.severity(v)
            let head = s == .good ? "Tempo on rhythm" : (v < Reference.tempo.typical ? "Quick backswing" : "Slow backswing")
            return ScoreRow(name: "Tempo", value: String(format: "%.1f : 1", v),
                            spokenValue: String(format: "%.1f to 1", v), severity: s, headline: head,
                            note: "Backswing time against downswing time. Tour players average 3.3 : 1 and nearly all sit between 2.4 and 5.5.")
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
            return ScoreRow(name: "Weight shift", value: text, spokenValue: spoken, severity: s,
                            headline: s == .good ? "Weight moved forward" : "Hung back at impact",
                            note: "How far your hips have moved toward the target by impact. Tour players average 15% and are almost never behind where they started.")
        case .overTheTop:
            guard let v = m.handPathShiftPct else { return nil }
            let s = Reference.handPathOutside.severity(v)
            let spoken = String(format: "%.0f percent %@", abs(v), v < 0 ? "inside" : "outside")
            return ScoreRow(name: "Hand path", value: String(format: "%+.0f%%", v), spokenValue: spoken, severity: s,
                            headline: s == .good ? "Hands came down on path" : "Hands came down outside",
                            note: "How far your hands come down outside (+) the path they went back on. Tour players average 9% and are nearly always under 40%. One swing can read 10 either way, so judge it over several.")
        case .clubPlane:
            guard let v = m.shaftSteepeningDeg else { return nil }
            let s = Reference.clubSteepening.severity(v)
            let head = s == .good ? "Club on plane" : "Club steepened"
            let (text, spoken) = deg(v)
            return ScoreRow(name: "Club coming down", value: text, spokenValue: spoken, severity: s, headline: head,
                            note: "Shaft steeper (+) or shallower (−) coming down than going back. Experimental.")
        }
    }

    static let measured: [FocusArea] = [.earlyExtension, .posture, .head, .tempo, .sway, .weightShift, .overTheTop, .clubPlane]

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

extension SwingMetrics {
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
