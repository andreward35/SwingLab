import Foundation

/// The shot the golfer wants rid of. Choosing one makes the scorecard lead with the body
/// movements coaches commonly link with it, in the order golf teaching blames them (see
/// Docs/swing-knowledge.md, "What ruins it"). The links from a movement to a ball flight are
/// taught, not measured: this app has never seen a sliced or topped ball, and a review of the
/// research (Docs/evidence-review.md) found none of these links measured for hook, fat or
/// thin. So the wording says "commonly linked", never "causes".
enum Miss: String, CaseIterable, Identifiable, Sendable {
    case slice, hook, fat, thin

    var id: String { rawValue }

    /// How it reads in the "Working on" menu.
    var title: String {
        switch self {
        case .slice: return "Slice (curves away)"
        case .hook: return "Hook (curves in)"
        case .fat: return "Fat (ground first)"
        case .thin: return "Thin or topped"
        }
    }

    /// How it reads inside a sentence.
    var name: String {
        switch self {
        case .slice: return "slice"
        case .hook: return "hook"
        case .fat: return "fat shot"
        case .thin: return "thin shot"
        }
    }

    struct Cause: Sendable {
        var area: FocusArea
        /// The movement, as it reads after "coaches commonly link it with".
        var why: String
    }

    /// The measurable movements coaches link with this miss, most often blamed first.
    var causes: [Cause] {
        switch self {
        case .slice:
            return [Cause(area: .overTheTop, why: "hands thrown outward from the top, which can bring the club across the ball"),
                    Cause(area: .clubPlane, why: "a shaft that steepens coming down, which can cut across the ball")]
        case .hook:
            return [Cause(area: .earlyExtension, why: "hips moving toward the ball, leaving the hands to flip the face shut"),
                    Cause(area: .posture, why: "standing up through the ball, leaving the hands to save the shot")]
        case .fat:
            return [Cause(area: .sway, why: "sliding off the ball going back, so the club bottoms out early"),
                    Cause(area: .weightShift, why: "hips that stay back from the target, so the club bottoms out behind the ball"),
                    Cause(area: .head, why: "a head that sinks a long way, bringing the club into the ground")]
        case .thin:
            return [Cause(area: .head, why: "a head that lifts, pulling the club up off the ball"),
                    Cause(area: .posture, why: "standing up through the ball, which raises the club"),
                    Cause(area: .earlyExtension, why: "hips moving toward the ball, which stands the body up"),
                    Cause(area: .sway, why: "sliding off the ball going back, so the low point wanders")]
        }
    }

    /// What decides this miss most directly, which this app cannot see. For curve this is the
    /// best-supported part of the whole subject: the clubface and the club's path.
    var unseen: String {
        switch self {
        case .slice: return "an open clubface or a weak grip"
        case .hook: return "a closed clubface or a strong grip"
        case .fat: return "the wrists letting go of their angle early (casting)"
        case .thin: return "the hands flicking at the ball (scooping)"
        }
    }

    /// Which camera angle shows this miss's causes.
    var bestAngle: String {
        switch self {
        case .slice, .hook, .thin: return "down the line"
        case .fat: return "face-on"
        }
    }

    /// How far off a cause was on this swing, counting only the way that fits the miss:
    /// a lifting head explains a thin shot and a dropping one a fat shot, not the reverse.
    func severity(of cause: Cause, in m: SwingMetrics) -> Severity? {
        guard let row = cause.area.row(m) else { return nil }
        guard cause.area == .head, let travel = m.headMoveImpactPct else { return row.severity }
        let issue = Reference.head(travel: travel, rise: m.filmedFaceOn ? nil : m.headRisePct).issue
        switch (self, issue) {
        case (.fat, .lifting), (.thin, .dropping): return .good
        default: return row.severity
        }
    }

    struct Lead: Sendable {
        /// The area the scorecard should lead with, or nil when this swing has no reading for any cause.
        var area: FocusArea?
        /// True when one of the usual causes was off on this swing.
        var found: Bool
        /// One sentence tying that area to the miss.
        var note: String
    }

    /// The first cause that was clearly off, else the first that was a little off, else the
    /// first with a reading (so its number still shows).
    func lead(_ m: SwingMetrics) -> Lead {
        let measured = causes.compactMap { cause in severity(of: cause, in: m).map { (cause, $0) } }
        guard let first = measured.first else {
            return Lead(area: nil, found: false,
                        note: "The body movements coaches commonly link with a \(name) show best filmed \(bestAngle). This clip has no reading for them.")
        }
        if let (cause, _) = measured.first(where: { $0.1 == .fault }) ?? measured.first(where: { $0.1 == .watch }) {
            return Lead(area: cause.area, found: true,
                        note: "For your \(name): coaches commonly link it with \(cause.why). That link is taught, not measured.")
        }
        return Lead(area: first.0.area, found: false,
                    note: "The body movements coaches commonly link with a \(name) were in range on this swing. If the ball still did it, look at \(unseen), which the camera can't see.")
    }
}

/// What the golfer picked under "Working on": one area, or a miss to get rid of.
/// Stored as one string so older choices keep working.
enum PracticeChoice: Hashable, Identifiable, Sendable {
    case area(FocusArea)
    case miss(Miss)

    init(raw: String) {
        if raw.hasPrefix("miss-"), let miss = Miss(rawValue: String(raw.dropFirst(5))) {
            self = .miss(miss)
        } else {
            self = .area(FocusArea(rawValue: raw) ?? .auto)
        }
    }

    var raw: String {
        switch self {
        case .area(let area): return area.rawValue
        case .miss(let miss): return "miss-" + miss.rawValue
        }
    }

    var id: String { raw }

    var title: String {
        switch self {
        case .area(let area): return area == .auto ? "Automatic" : area.title
        case .miss(let miss): return "My miss: " + miss.name
        }
    }

    /// The area to lead with for this swing, and for a miss the sentence that explains why.
    /// `recent` is the golfer's latest swings, used by Automatic.
    func lead(for m: SwingMetrics, recent: [SwingMetrics]) -> (area: FocusArea, note: String?) {
        switch self {
        case .area(let chosen):
            return (chosen.resolved(recent: recent), nil)
        case .miss(let miss):
            let lead = miss.lead(m)
            return (lead.area ?? FocusArea.mostCommonFault(in: recent.isEmpty ? [m] : recent), lead.note)
        }
    }
}
