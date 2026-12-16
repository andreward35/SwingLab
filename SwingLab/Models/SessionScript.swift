import Foundation

/// What range mode shows and says about one swing.
///
/// One place decides it, so the screen, the voice and the written run-through of a session
/// (`Docs/session-script.md`, made from the reference swings by `Tools/baseline/evaluate`)
/// cannot drift apart: range mode calls `SessionScript.call` for every swing.
struct SwingCall {
    /// The area the result leads with.
    var focus: FocusArea
    /// Working on a miss: the sentence tying this area to it, shown on the opened card.
    var note: String?
    /// The quiet line on the screen: verdict, number, and how it compares with the golfer's usual.
    var title: String
    var value: String?
    var standing: String?
    var severity: Severity?
    /// What is said aloud, or nil for silence.
    var spoken: String?
}

enum SessionScript {
    /// The result of one swing. `recent` is the golfer's latest measured swings, newest first
    /// (Automatic picks its area from them); `coaching` is headphone coaching, which overrides
    /// the voice setting.
    static func call(for m: SwingMetrics, choice: PracticeChoice, recent: [SwingMetrics],
                     baseline: PersonalBaseline, voice: VoiceMode, coaching: Bool) -> SwingCall {
        let focus: FocusArea
        var note: String?
        if m.tempoRatio != nil {
            // Working on a miss: lead with whichever movement linked with it showed on this swing.
            let lead = choice.lead(for: m, recent: recent)
            focus = lead.area
            note = lead.note
        } else if case .area(let chosen) = choice {
            focus = chosen.resolved(recent: recent)
        } else {
            focus = FocusArea.mostCommonFault(in: recent)
        }
        let top = m.scorecard(focus: focus).headline
        // Automatic lands on tempo when nothing has been off lately. That is not something the
        // golfer chose to work on, so the quiet voice says nothing about it: silence means fine.
        let defaulted = focus == .tempo && choice != .area(.tempo)
        let spoken = coaching ? Coaching.line(for: m, focus: focus, baseline: baseline)
            : (defaulted && voice == .whenOff ? nil : voice.line(for: m, focus: focus, baseline: baseline))
        return SwingCall(focus: focus, note: note,
                         title: top?.headline ?? (m.tempoRatio == nil ? "No full swing found" : (m.pictureMoved ? "Picture moved" : "Swing saved")),
                         value: top?.value, standing: baseline.phrase(focus, m), severity: top?.severity,
                         spoken: spoken)
    }

    /// A whole session as range mode runs it.
    struct Played {
        var calls: [SwingCall]
        var summary: SessionSummary
        /// The summary in one breath, said when the session is ended from the watch or with
        /// headphones in.
        var spokenSummary: String
    }

    /// `swings` in the order they were hit. `history` is everything measured before the
    /// session, newest first: the golfer's usual is worked out from it once, when the session
    /// starts, and does not move during it.
    static func play(swings: [SwingMetrics], choice: PracticeChoice, history: [SwingMetrics] = [],
                     voice: VoiceMode, coaching: Bool) -> Played {
        let baseline = PersonalBaseline.make(from: history)
        var latest = history
        var calls: [SwingCall] = []
        for m in swings {
            latest.insert(m, at: 0)
            calls.append(call(for: m, choice: choice, recent: Array(latest.prefix(10)), baseline: baseline,
                              voice: voice, coaching: coaching))
        }
        let summary = SessionSummary.make(swings: swings, baseline: baseline)
        return Played(calls: calls, summary: summary, spokenSummary: summary.spoken)
    }

    /// How much was said: for holding a session to "quiet".
    struct Talk {
        var swings = 0
        var spokenTo = 0        // swings after which something was said
        var words = 0
        var longest = 0         // the longest single line, in words

        mutating func add(_ calls: [SwingCall]) {
            for call in calls {
                swings += 1
                guard let line = call.spoken else { continue }
                let count = line.split(separator: " ").count
                spokenTo += 1
                words += count
                longest = max(longest, count)
            }
        }
    }
}
