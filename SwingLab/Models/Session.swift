import Foundation

// Looking at a whole practice session instead of one swing, and comparing a golfer with their
// own usual swing instead of a tour model. Plain value types so the maths can be tested on its
// own (see Tools/swifttest).

enum SessionMath {
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// A spread that one wild swing can't inflate (median distance from the median, scaled to match a standard deviation).
    static func spread(_ values: [Double]) -> Double? {
        guard values.count >= 3, let mid = median(values) else { return nil }
        return median(values.map { abs($0 - mid) }).map { $0 * 1.4826 }
    }

    /// Splits swings into sessions: a new session starts after a gap longer than `gap` seconds.
    /// `dates` must be oldest first. Returns index ranges into `dates`.
    static func sessions(dates: [Date], gap: TimeInterval = 45 * 60) -> [Range<Int>] {
        guard !dates.isEmpty else { return [] }
        var result: [Range<Int>] = []
        var start = 0
        for i in 1..<dates.count where dates[i].timeIntervalSince(dates[i - 1]) > gap {
            result.append(start..<i)
            start = i
        }
        result.append(start..<dates.count)
        return result
    }
}

extension FocusArea {
    /// The raw number this area is judged on.
    func reading(_ m: SwingMetrics) -> Double? {
        switch self {
        case .auto: return nil
        case .earlyExtension: return m.hipDriftPct
        case .posture: return m.postureChange
        case .head: return m.headMoveImpactPct
        case .tempo: return m.tempoRatio
        case .sway: return m.swayPct
        case .weightShift: return m.hipShiftImpactPct
        case .overTheTop: return m.handPathShiftPct
        case .clubPlane: return m.shaftSteepeningDeg
        }
    }

    /// The scorecard line for a bare number (used for a session's typical value).
    func row(value: Double) -> ScoreRow? {
        var m = SwingMetrics()
        switch self {
        case .auto: return nil
        case .earlyExtension: m.hipDriftPct = value
        case .posture: m.postureChange = value
        case .head: m.headMoveImpactPct = value
        case .tempo: m.tempoRatio = value
        case .sway: m.swayPct = value
        case .weightShift: m.hipShiftImpactPct = value
        case .overTheTop: m.handPathShiftPct = value
        case .clubPlane: m.shaftSteepeningDeg = value
        }
        return row(m)
    }

    /// How far off a swing was in this area: 0 is ideal, bigger is worse.
    /// Tempo is judged against the golfer's own usual tempo when there is one.
    func amountOff(_ m: SwingMetrics, usualTempo: Double? = nil) -> Double? {
        guard let v = reading(m) else { return nil }
        switch self {
        case .auto: return nil
        case .earlyExtension, .sway, .clubPlane: return max(0, v)
        case .overTheTop: return max(0, v - Reference.handPathOutside.typical)
        case .weightShift: return max(0, Reference.hipShiftAtImpact.typical - v)
        case .posture: return max(0, -v)
        case .head: return abs(v)
        case .tempo: return abs(v - (usualTempo ?? Reference.tempo.typical))
        }
    }

    /// Differences smaller than this are measurement noise, not a change in the swing.
    var noiseFloor: Double {
        switch self {
        case .tempo: return 0.15
        case .posture, .clubPlane: return 2
        case .overTheTop: return 10
        case .weightShift: return 4
        default: return 2
        }
    }

    /// The professionals' range this area is judged against. Nil where there is none yet.
    var band: Reference.Band? {
        switch self {
        case .auto, .clubPlane: return nil
        case .earlyExtension: return Reference.hipsTowardBall
        case .posture: return Reference.postureChange
        case .head: return Reference.headTravel
        case .tempo: return Reference.tempo
        case .sway: return Reference.sway
        case .weightShift: return Reference.hipShiftAtImpact
        case .overTheTop: return Reference.handPathOutside
        }
    }

    /// What to call a session whose middle swing is inside the one-swing limit but past the
    /// tighter session one: a tendency, worded as one.
    func tendency(sessionMiddle v: Double) -> String? {
        guard let band, band.leans(v) else { return nil }
        switch self {
        // Tempo has no tendency: where it sits against the professionals is never the thing
        // to work on, only whether it repeats.
        case .auto, .clubPlane, .tempo: return nil
        case .earlyExtension: return "Hips tend toward the ball"
        case .posture: return "Chest tends to come up through impact"
        case .head: return "Head tends to travel far"
        case .sway: return "Tends to sway going back"
        case .weightShift: return "Hips tend to stay back from the target"
        case .overTheTop: return "Hands tend to come down outside"
        }
    }

    var shortName: String {
        switch self {
        case .auto: return "Automatic"
        case .earlyExtension: return "Hips toward ball"
        case .posture: return "Posture"
        case .head: return "Head"
        case .tempo: return "Tempo"
        case .sway: return "Sway"
        case .weightShift: return "Hips to target"
        case .overTheTop: return "Hand path"
        case .clubPlane: return "Club coming down"
        }
    }

    /// One thing to try next time, for the session summary. Worded as what coaches commonly
    /// use, because none of these has been tested (see `Advice`).
    var drill: String? {
        let text: String
        switch self {
        case .auto: return nil
        case .earlyExtension:
            text = "Chair drill: set up with your backside touching a chair back or your bag and make slow swings keeping contact through impact."
        case .posture:
            text = "Make half swings holding your chest over the ball until after contact, then build up speed."
        case .head:
            text = "Pick a spot just behind the ball and keep your eyes on it until the club has passed through."
        case .tempo:
            text = "Count \"one-and-two\" on the way back and \"three\" at the ball, the same on every swing. The tempo trainer on the Trends tab plays the beat."
        case .sway:
            text = "Put a club or bag just outside your trail hip and turn in the backswing without bumping it."
        case .weightShift:
            text = "Step-through drill: hit half shots and let your trail foot step toward the target right after contact, like walking after the ball."
        case .overTheTop, .clubPlane:
            // Worded about the club's path, not a body part: in the one study of golfers changing
            // their swing path, a cue about the trail elbow did worst and a picture of the
            // club's path did best (Docs/swing-fundamentals.md).
            text = "Pump drill: from the top, rehearse the start down twice, letting the club head drop so it would reach the ball from your side of the target line, then swing through on the third."
        }
        return Advice.drill(text)
    }
}

/// What this golfer's swing usually looks like, from their own recent swings.
struct PersonalBaseline {
    struct Area {
        var usual: Double       // typical amount off (see FocusArea.amountOff)
        var spread: Double      // how much that varies swing to swing
        var count: Int
    }

    enum Standing: String { case better, usual, worse }

    static let minimumSwings = 5
    static let window = 30

    var areas: [FocusArea: Area] = [:]
    /// The golfer's own typical tempo ratio. Tempo is personal: repeating it matters more than matching 3 : 1.
    var usualTempo: Double?
    var usualTempoValue: String? { usualTempo.map { String(format: "%.1f : 1", $0) } }

    /// `history` in any order; only the most recent `window` matter, so pass newest first or trim beforehand.
    static func make(from history: [SwingMetrics]) -> PersonalBaseline {
        let recent = Array(history.prefix(window)).filter { $0.impactTime != nil }
        var baseline = PersonalBaseline()
        let tempos = recent.compactMap { $0.tempoRatio }
        if tempos.count >= minimumSwings { baseline.usualTempo = SessionMath.median(tempos) }
        for area in FocusArea.measured {
            let offs = recent.compactMap { area.amountOff($0, usualTempo: baseline.usualTempo) }
            guard offs.count >= minimumSwings, let mid = SessionMath.median(offs) else { continue }
            baseline.areas[area] = Area(usual: mid, spread: SessionMath.spread(offs) ?? 0, count: offs.count)
        }
        return baseline
    }

    /// Whether an amount off is better than, about the same as, or worse than this golfer's usual.
    /// Tempo is only ever "usual" or "worse" (off the golfer's rhythm), and only when it differs
    /// from their usual by more than one reading can be trusted to (`Reference.tempoOffUsual`).
    func standing(_ area: FocusArea, amountOff off: Double) -> Standing? {
        if area == .tempo {
            guard let usualTempo, usualTempo > 0 else { return nil }
            return off / usualTempo > Reference.tempoOffUsual ? .worse : .usual
        }
        guard let a = areas[area] else { return nil }
        let tolerance = max(a.spread, area.noiseFloor)
        if off < a.usual - tolerance { return .better }
        if off > a.usual + tolerance { return .worse }
        return .usual
    }

    func standing(_ area: FocusArea, _ m: SwingMetrics) -> Standing? {
        guard let off = area.amountOff(m, usualTempo: usualTempo) else { return nil }
        return standing(area, amountOff: off)
    }

    /// "Better than your usual", for the result shown after a swing. Tempo has no better or
    /// worse, only nearer to or further from the golfer's own rhythm.
    func phrase(_ area: FocusArea, _ m: SwingMetrics) -> String? {
        if area == .tempo {
            switch standing(area, m) {
            case .better?, .usual?: return "Your usual rhythm"
            case .worse?: return "Off your usual rhythm"
            case nil: return nil
            }
        }
        switch standing(area, m) {
        case .better?: return "Better than your usual"
        case .usual?: return "About your usual"
        case .worse?: return "Worse than your usual"
        case nil: return nil
        }
    }
}

/// A practice session judged as a whole: what kept happening, not what happened once.
struct SessionSummary {
    struct Line: Identifiable {
        var id: String { area.rawValue }
        var area: FocusArea
        var typical: ScoreRow           // the scorecard line for the session's middle value
        var flagged: Int                // swings where this was off
        var faults: Int                 // of those, how many were clearly off
        var measured: Int               // swings with a reading
        var spread: Double?             // swing-to-swing variation of the raw number
        var repeating: Bool
        var standing: PersonalBaseline.Standing?
        /// Set when the session's middle swing is in range for one swing but past the tighter
        /// session limit: "Hips tend toward the ball".
        var tendency: String? = nil
        /// Tempo only: quicker or slower than tour players but steady from swing to swing, so it
        /// is this golfer's own rhythm and never the thing to work on.
        var ownRhythm = false
    }

    var swingCount = 0
    var measuredCount = 0
    var practiceCount = 0
    var lines: [Line] = []
    var mainFault: Line?
    /// The most pronounced tendency, when nothing repeated as a fault.
    var mainTendency: Line?
    var headline = ""
    var detail = ""
    var drill: String?
    var comparison: String?

    /// A fault counts as repeating when it shows in at least half the measured swings, and at
    /// least twice (three times in sessions of six or more). One bad swing is not a pattern.
    static func isRepeating(flagged: Int, of measured: Int) -> Bool {
        guard measured >= 2 else { return false }
        let minimum = measured >= 6 ? 3 : 2
        return flagged >= minimum && flagged * 2 >= measured
    }

    /// Whether a session's tempo readings repeat closely enough to be called this golfer's own
    /// rhythm (see `Reference.tempoSteadyWithin`). Two readings are enough to tell.
    static func isSteadyTempo(_ readings: [Double]) -> Bool {
        guard readings.count >= 2, let mid = SessionMath.median(readings), mid > 0,
              let scatter = SessionMath.median(readings.map { abs($0 - mid) }) else { return false }
        return scatter * 1.4826 / mid <= Reference.tempoSteadyWithin
    }

    static func make(swings: [SwingMetrics], baseline: PersonalBaseline? = nil) -> SessionSummary {
        var summary = SessionSummary()
        summary.swingCount = swings.count
        let measured = swings.filter { $0.impactTime != nil }
        summary.measuredCount = measured.count
        summary.practiceCount = measured.filter { $0.ballStruck == false }.count

        for area in FocusArea.measured {
            let readings = measured.compactMap { area.reading($0) }
            guard !readings.isEmpty, let mid = SessionMath.median(readings), let typical = area.row(value: mid) else { continue }
            let severities = measured.compactMap { area.outsideRange($0) }
            let faults = severities.filter { $0 == .fault }.count
            let flagged = severities.filter { $0 != .good }.count
            var standing: PersonalBaseline.Standing?
            if let baseline {
                let offs = measured.compactMap { area.amountOff($0, usualTempo: baseline.usualTempo) }
                if let off = SessionMath.median(offs) { standing = baseline.standing(area, amountOff: off) }
            }
            // A steady lean that no single swing's limit catches. Needs enough swings for the
            // middle one to mean something.
            let enough = readings.count >= Reference.sessionSwingsNeeded
            let tendency = enough && typical.severity == .good ? area.tendency(sessionMiddle: mid) : nil
            var repeating = isRepeating(flagged: flagged, of: readings.count)
            // Tempo is judged only against itself. Outside the professionals' range and steady,
            // it is the golfer's own rhythm: shown on its line, never the headline. What can
            // lead is a tempo outside that range that also kept changing.
            let leans = enough && Reference.tempo.severity(mid) == .good && Reference.tempo.leans(mid)
            let ownRhythm = area == .tempo && (repeating || leans) && isSteadyTempo(readings)
            if ownRhythm { repeating = false }
            summary.lines.append(Line(area: area, typical: typical, flagged: flagged, faults: faults,
                                      measured: readings.count, spread: SessionMath.spread(readings),
                                      repeating: repeating, standing: standing,
                                      tendency: tendency, ownRhythm: ownRhythm))
        }

        // The one thing to take away: the repeating fault that showed most often (clear faults weigh double).
        func weight(_ l: Line) -> Double { Double(l.flagged + l.faults) / Double(max(1, l.measured)) }
        summary.mainFault = summary.lines.filter { $0.repeating }.max { weight($0) < weight($1) }
        if summary.mainFault == nil {
            func lean(_ l: Line) -> Double {
                guard let band = l.area.band, let v = SessionMath.median(measured.compactMap { l.area.reading($0) }) else { return 0 }
                return band.leanAmount(v)
            }
            summary.mainTendency = summary.lines.filter { $0.tendency != nil }.max { lean($0) < lean($1) }
        }

        if summary.measuredCount == 0 {
            summary.headline = "No swings measured"
            summary.detail = summary.swingCount == 0 ? "Nothing was recorded this session."
                : "The clips are saved for replay, but none were measured."
        } else if summary.measuredCount == 1 {
            summary.headline = "One swing isn't a pattern"
            summary.detail = "Record a few more next time and this page will show what keeps happening."
        } else if let main = summary.mainFault {
            // Name the fault from the swings that had it: the session's middle swing can sit just
            // inside the limit while half the swings are past it.
            let off = measured.filter { main.area.outsideRange($0).map { $0 != .good } ?? false }.compactMap { main.area.reading($0) }
            let offRow = SessionMath.median(off).flatMap { main.area.row(value: $0) }
            let tempos = measured.compactMap { $0.tempoRatio }
            if main.area == .tempo, let low = tempos.min(), let high = tempos.max() {
                // Tempo only leads when it would not repeat: the changing is what to work on,
                // never the number, quick or slow.
                summary.headline = "Tempo kept changing"
                summary.detail = String(format: "It ran from %.1f : 1 to %.1f : 1 and was outside the tour range in \(main.flagged) of \(main.measured) swings. A rhythm you repeat matters more than the number itself.", low, high)
            } else {
                let name = offRow.map { $0.severity == .good ? main.typical.headline : $0.headline } ?? main.typical.headline
                summary.headline = "\(name) in \(main.flagged) of \(main.measured) swings"
                summary.detail = "Typical: \(main.typical.value). \(main.typical.note)"
            }
            summary.drill = main.area.drill
        } else if let lean = summary.mainTendency, let name = lean.tendency {
            summary.headline = name
            summary.detail = "Your middle swing: \(lean.typical.value). No single swing was far outside what tour players do, but across \(lean.measured) swings that is further than nine in ten of them average. Something to keep an eye on."
            summary.drill = lean.area.drill
        } else {
            summary.headline = "Nothing kept standing out"
            let oneOffs = summary.lines.filter { $0.flagged > 0 && !$0.ownRhythm }.map { $0.area.shortName.lowercased() }
            let every = summary.lines.contains { $0.ownRhythm } ? "Every other measured area" : "Every measured area"
            summary.detail = oneOffs.isEmpty ? "\(every) was inside the tour range on every swing."
                : "A swing or two was outside the tour range (\(oneOffs.joined(separator: ", "))), but not often enough to chase."
        }
        // Said after whatever leads, and never instead of it.
        if summary.measuredCount >= 2, let tempo = summary.lines.first(where: { $0.ownRhythm }) {
            let side = (SessionMath.median(measured.compactMap { $0.tempoRatio }) ?? 0) < Reference.tempo.typical ? "quicker" : "slower"
            summary.detail += " Your tempo (\(tempo.typical.value)) is \(side) than most tour players', but it was steady from swing to swing. That makes it your own rhythm, and repeating it matters more than matching theirs."
        }

        if let main = summary.mainFault ?? summary.mainTendency, let standing = main.standing {
            switch standing {
            case .better: summary.comparison = "That's better than your usual."
            case .usual: summary.comparison = "That's about your usual."
            case .worse: summary.comparison = "That's worse than your usual."
            }
        } else if summary.mainFault == nil, summary.mainTendency == nil {
            // Nothing past the professionals' range kept showing, so the session is read
            // against the golfer's own usual. Needs enough swings for the middle one to mean
            // something. Tempo is left to its own line.
            let judged = summary.lines.filter { $0.area != .tempo && $0.standing != nil && $0.measured >= Reference.sessionSwingsNeeded }
            let better = judged.filter { $0.standing == .better }.map { $0.area.shortName.lowercased() }
            let worse = judged.filter { $0.standing == .worse }.map { $0.area.shortName.lowercased() }
            if !judged.isEmpty {
                var parts: [String] = []
                if !better.isEmpty { parts.append("better on " + better.joined(separator: ", ")) }
                if !worse.isEmpty { parts.append("worse on " + worse.joined(separator: ", ")) }
                summary.comparison = parts.isEmpty ? "Everything measured was about your usual."
                    : "Against your own usual: " + parts.joined(separator: "; ") + "."
            }
        }
        return summary
    }
}

extension SessionSummary {
    /// The summary in one breath, for when the session is ended from the wrist or heard through
    /// headphones and nobody is looking at the phone.
    var spoken: String {
        let swings = "\(swingCount) swing\(swingCount == 1 ? "" : "s")"
        guard measuredCount >= 2 else { return "Session over. \(swings)." }
        var parts = ["Session over.", "\(swings).", headline + "."]
        if let comparison { parts.append(comparison) }
        return parts.joined(separator: " ")
    }
}

/// How much the phone talks during a session.
enum VoiceMode: String, CaseIterable, Identifiable {
    case never, whenOff, always
    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: return "Never"
        case .whenOff: return "Only when something's off"
        case .always: return "After every swing"
        }
    }

    /// What to say after a swing, or nil to stay silent.
    func line(for m: SwingMetrics, focus: FocusArea, baseline: PersonalBaseline? = nil) -> String? {
        switch self {
        case .never:
            return nil
        case .always:
            // Working on tempo and off the golfer's own rhythm: say that, as the quiet voice would.
            if focus == .tempo, baseline?.standing(.tempo, m) == .worse, let row = focus.row(m) {
                return "Tempo off your usual rhythm. \(row.spokenValue)."
            }
            return m.spokenSummary(focus: focus)
        case .whenOff:
            // Tempo is only "off" against the golfer's own usual, never against the professionals.
            if focus == .tempo {
                guard let row = focus.row(m), baseline?.standing(.tempo, m) == .worse else { return nil }
                return "Tempo off your usual rhythm. \(row.spokenValue)."
            }
            // Silence means the thing you're working on was fine. No full swing found is also not worth interrupting for.
            guard m.tempoRatio != nil, let row = focus.row(m), row.severity != .good else { return nil }
            return "\(row.headline). \(row.spokenValue)."
        }
    }
}

/// Spoken coaching for headphones: private, so it can talk after every swing and add one pointer.
enum Coaching {
    /// One thought to take into the next swing. Each points at the club, the ground, the ball
    /// or a picture, not at a body part: in the studies found, cues about the body helped
    /// golfers no more than saying nothing, and cues about what the swing acts on helped more.
    /// The body description stays in the written scorecard. None of these wordings has been
    /// tested itself. Tempo gets no "slower" or "quicker": only the golfer's own beat.
    static func cue(_ area: FocusArea, _ m: SwingMetrics) -> String? {
        switch area {
        case .auto: return nil
        case .earlyExtension: return "Next swing, stay against a wall behind you until the ball has gone."
        case .posture: return "Next swing, brush the ground where the ball was."
        case .head: return "Next swing, watch the spot where the ball was until it has gone."
        case .tempo: return m.tempoRatio == nil ? nil : "Next swing, the same beat as your usual."
        case .sway: return "Next swing, picture a barrel around you and wind up inside it."
        case .weightShift: return "Next swing, push off the ground under your lead foot."
        case .overTheTop: return "Next swing, let the club fall behind you before it swings out to the ball."
        case .clubPlane: return "Next swing, let the club fall behind you before it swings out to the ball."
        }
    }

    /// The verdict on what you're working on, then a single pointer. Short enough to hear while you tee up the next ball.
    static func line(for m: SwingMetrics, focus: FocusArea, baseline: PersonalBaseline? = nil) -> String {
        guard m.tempoRatio != nil else { return "Didn't catch a full swing." }
        var parts: [String] = []
        if m.ballStruck == false { parts.append("Practice swing.") }
        let others = FocusArea.measured.filter { $0 != focus }.compactMap { area in area.row(m).map { (area, $0) } }
        guard let row = focus.row(m) else {
            // No reading for the focus area on this swing: mention the worst other thing, if any.
            if let (area, other) = others.first(where: { $0.1.severity == .fault }) {
                parts.append("\(other.headline).")
                if let cue = cue(area, m) { parts.append(cue) }
            } else {
                parts.append(m.pictureMoved ? "The picture moved. Swing saved." : "Swing saved.")
            }
            return parts.joined(separator: " ")
        }
        if focus == .tempo {
            // No "good" or "off" against the professionals: the number, then the golfer's own usual.
            parts.append("Tempo \(row.spokenValue).")
            switch baseline?.standing(.tempo, m) {
            case .worse?:
                parts.append("Off your usual rhythm.")
                if let cue = cue(.tempo, m) { parts.append(cue) }
            case .better?, .usual?:
                parts.append("Your usual rhythm. Same again.")
            case nil:
                // No usual to compare with yet: the number, and how the rest of the swing looked.
                if let (_, other) = others.first(where: { $0.1.severity == .fault }) {
                    parts.append("Watch this: \(other.headline.lowercased()).")
                } else if others.allSatisfy({ $0.1.severity == .good }) {
                    parts.append("Everything else looks good.")
                }
            }
            return parts.joined(separator: " ")
        }
        if row.severity == .good {
            parts.append("Good. \(row.headline).")
            if baseline?.standing(focus, m) == .better { parts.append("Better than your usual.") }
            if let (_, other) = others.first(where: { $0.1.severity == .fault }) {
                parts.append("Watch this: \(other.headline.lowercased()).")
            } else {
                parts.append("Same again.")
            }
        } else {
            parts.append("\(row.headline), \(row.spokenValue).")
            if baseline?.standing(focus, m) == .better { parts.append("Still better than your usual.") }
            if let cue = cue(focus, m) { parts.append(cue) }
        }
        return parts.joined(separator: " ")
    }
}
