import Foundation

/// What range mode says aloud about the setup, so nobody has to walk back and read the phone.
///
/// The phone is propped up a few metres away. Its setup checks (whole body in the picture, phone
/// steady and upright) were only ever shown as text on a screen the golfer can't read from the
/// mat. This turns them into speech, sparingly: "Ready" once when everything is fine, a problem
/// only after it has lasted a few seconds, and at most a couple of times each. It only speaks
/// to a golfer who is standing in one place: someone propping the phone up, walking to the mat
/// or off fetching balls is left alone. Pure rules, so they are tested without a camera.
struct RangeMinder {

    /// What the camera and the phone report at one moment.
    struct Look {
        var framing: SetupGuide.Framing
        /// Where the golfer's hips are in the picture (0...1 each way), or nil when they can't
        /// be seen. Used only to tell standing in place from walking about.
        var spot: (x: Double, y: Double)?
        var steady = true
        var leaning = false         // the phone leans or tips enough to spoil posture angles
        var lightOK = true
        var cameraLive = true
        /// A swing is being measured or a result is being spoken: nothing may talk over it.
        var busy = false
    }

    enum Problem: String, CaseIterable {
        case cutOff, tooFar, tooClose, offCentre, moving, leaning

        var spoken: String {
            switch self {
            case .cutOff: return "I can't see all of you. Stand so you're in the picture from head to feet."
            case .tooFar: return "You're a long way off. Bring the phone closer."
            case .tooClose: return "Too close. Move the phone back."
            case .offCentre: return "Stand nearer the middle of the picture."
            case .moving: return "The phone is moving. Prop it somewhere solid."
            case .leaning: return "The phone isn't upright. Straighten it."
            }
        }
    }

    /// A problem is only said once it has lasted this long: a swing, a waggle or bending down to
    /// tee a ball is over sooner.
    static let settle = 3.0
    /// The phone moving has to last longer: it wobbles for a moment whenever it is touched.
    static let settleMoving = 8.0
    /// Hips that stay within this much of the picture count as standing in one place.
    static let standingWithin = 0.06
    /// Everything has to be fine for this long before "Ready".
    static let readyAfter = 2.0
    /// A problem that is still there is repeated once, after this long, and then dropped.
    static let repeatAfter = 40.0
    static let timesEach = 2

    /// The short name of what was last said, for Diagnostics ("ready", "cutOff", ...).
    private(set) var lastSaid: String?

    private var problem: Problem?
    private var since = 0.0
    private var saidAt: [Problem: Double] = [:]
    private var saidCount: [Problem: Int] = [:]
    private var goodSince: Double?
    private var anchor: (x: Double, y: Double)?
    private var saidReady = false
    private var owesAllClear = false
    private var saidDim = false

    /// The session has been resting with nobody about: whoever steps back in hears "Ready" again,
    /// so they know it is watching.
    mutating func rested() {
        saidReady = false
        owesAllClear = false
    }

    /// The first thing wrong, in the order the screen lists them.
    static func problem(in look: Look) -> Problem? {
        switch look.framing {
        case .cutOff: return .cutOff
        case .tooFar: return .tooFar
        case .tooClose: return .tooClose
        case .offCentre: return .offCentre
        case .nobody, .good: break
        }
        if !look.steady { return .moving }
        if look.leaning { return .leaning }
        return nil
    }

    /// Call a couple of times a second with what the camera sees. Returns a line to say, or nil.
    mutating func step(_ look: Look, t: Double) -> String? {
        // Camera away, nobody there, or a result on its way: say nothing and start timing afresh,
        // so a problem has to last from when the golfer is back and free to hear it.
        guard look.cameraLive, !look.busy, look.framing != .nobody, let spot = look.spot else {
            problem = nil
            goodSince = nil
            anchor = nil
            return nil
        }
        // Walking about (or the phone being carried, which moves everybody in the picture):
        // timing starts again from wherever the golfer comes to rest.
        var moved = true
        if let anchor, abs(spot.x - anchor.x) <= Self.standingWithin, abs(spot.y - anchor.y) <= Self.standingWithin { moved = false }
        if moved {
            anchor = spot
            since = t
            goodSince = nil
        }
        if let now = Self.problem(in: look) {
            goodSince = nil
            if now != problem {
                problem = now
                since = t
            }
            guard t - since >= (now == .moving ? Self.settleMoving : Self.settle) else { return nil }
            let count = saidCount[now] ?? 0
            if count >= Self.timesEach { return nil }
            if let last = saidAt[now], t - last < Self.repeatAfter { return nil }
            saidAt[now] = t
            saidCount[now] = count + 1
            owesAllClear = true
            lastSaid = now.rawValue
            return now.spoken
        }
        problem = nil
        let start = goodSince ?? t
        goodSince = start
        guard t - start >= Self.readyAfter else { return nil }
        if !saidReady {
            saidReady = true
            owesAllClear = false
            lastSaid = "ready"
            return "Ready. I can see all of you."
        }
        if owesAllClear {
            owesAllClear = false
            lastSaid = "better"
            return "That's better. Ready."
        }
        if !look.lightOK, !saidDim {
            saidDim = true
            lastSaid = "dim"
            return "It's dim here, so tracking will be less reliable."
        }
        return nil
    }
}

/// Looks after the phone itself during a long session in the sun: heat and battery.
///
/// Recording slow motion for an hour heats a phone, and a hot phone takes the camera away with no
/// warning. Dropping to normal speed in good time keeps the session going. Pure rules.
struct PhoneCare {
    enum Heat: Int, Comparable {
        case fine, warm, hot, tooHot
        static func < (a: Heat, b: Heat) -> Bool { a.rawValue < b.rawValue }
    }

    struct Advice: Equatable {
        var say: String?
        /// Record at this many pictures a second from now on.
        var fps: Int?
        /// The short name of what happened, for Diagnostics.
        var event: String?
    }

    /// The speed a hot phone is dropped to: the slowest the app records at, and still enough to
    /// time a swing.
    static let coolFPS = 60

    private var loweredSpeed = false
    private var saidTooHot = false
    private var saidBattery20 = false
    private var saidBattery10 = false
    private var saidFull = false

    /// Under this much free space a session of slow-motion clips may not fit.
    static let nearlyFullGB = 2.0

    /// `battery` is 0...1, or nil when the phone doesn't report it. `freeGB` is the space left
    /// on the phone, or nil when it hasn't been looked at.
    mutating func step(heat: Heat, battery: Double?, charging: Bool, fps: Int, freeGB: Double? = nil) -> Advice {
        if let freeGB, freeGB < Self.nearlyFullGB, !saidFull {
            saidFull = true
            return Advice(say: "The phone is nearly full. Swings may stop being saved.", fps: nil, event: "nearly full")
        }
        if heat >= .tooHot, !saidTooHot {
            saidTooHot = true
            let lower = fps > Self.coolFPS && !loweredSpeed
            loweredSpeed = true
            return Advice(say: "The phone is too hot. Move it into the shade.", fps: lower ? Self.coolFPS : nil, event: "too hot")
        }
        if heat >= .hot, !loweredSpeed, fps > Self.coolFPS {
            loweredSpeed = true
            return Advice(say: "The phone is getting hot, so I'm recording at normal speed to let it cool.", fps: Self.coolFPS, event: "hot, slowed to \(Self.coolFPS)")
        }
        if let battery, !charging {
            if battery <= 0.10, !saidBattery10 {
                saidBattery10 = true
                saidBattery20 = true
                return Advice(say: "Battery at 10 percent.", fps: nil, event: "battery 10")
            }
            if battery <= 0.20, !saidBattery20 {
                saidBattery20 = true
                return Advice(say: "Battery at 20 percent.", fps: nil, event: "battery 20")
            }
        }
        return Advice()
    }
}

/// Lets a range session look after itself when the golfer walks off.
///
/// With nobody in the picture for a few minutes the session rests: it records at normal speed,
/// which is what keeps a phone cool, and picks up again when somebody steps back in. With nobody
/// there for a long while, or no swing for longer still (a neighbour in the picture can keep it
/// awake), the session is over: the camera stops and the summary is kept. Pure rules.
struct SessionRest {
    enum Action: Equatable { case rest, wake, end }

    static let restAfter = 3 * 60.0
    static let endAfterNobody = 15 * 60.0
    static let endAfterNoSwing = 45 * 60.0

    private(set) var resting = false
    private var lastSeen: Double?
    private var lastSwing: Double?
    private var lastStep: Double?
    private var ended = false

    /// A longer silence than this between two calls means the app itself was away (a phone
    /// call, a message, the lock button), not the golfer.
    static let awayGap = 5.0

    /// Call a couple of times a second. `swinging` is true while a swing is being saved or measured.
    mutating func step(someoneInView: Bool, swinging: Bool, t: Double) -> Action? {
        guard !ended else { return nil }
        // Time the app spent in the background is not counted as anybody's absence: the golfer
        // coming back to the app must not find the session resting, or over.
        if let last = lastStep, t - last > Self.awayGap {
            let gap = t - last
            if let seen = lastSeen { lastSeen = seen + gap }
            if let swing = lastSwing { lastSwing = swing + gap }
        }
        lastStep = t
        // The session opening counts as both: an abandoned phone still ends by itself.
        if lastSeen == nil { lastSeen = t }
        if lastSwing == nil || swinging { lastSwing = t }
        if someoneInView || swinging {
            lastSeen = t
            if resting {
                resting = false
                return .wake
            }
            if t - (lastSwing ?? t) >= Self.endAfterNoSwing {
                ended = true
                return .end
            }
            return nil
        }
        if t - (lastSeen ?? t) >= Self.endAfterNobody {
            ended = true
            return .end
        }
        if !resting, t - (lastSeen ?? t) >= Self.restAfter {
            resting = true
            return .rest
        }
        return nil
    }
}

/// Which old swing videos to remove, for golfers who choose not to keep them for ever.
///
/// Slow-motion clips are large and the measurements are what the trends are built from, so the
/// app can drop the video of old swings and keep everything measured. Off unless chosen in
/// Settings, and a swing the golfer wrote notes on or drew on keeps its video. Pure rules.
enum VideoKeeping {
    /// The choices offered, in days. 0 keeps every video.
    static let choices = [0, 90, 30]

    static func title(days: Int) -> String {
        switch days {
        case 0: return "For ever"
        case 30: return "1 month"
        case 90: return "3 months"
        default: return "\(days) days"
        }
    }

    /// `measured` is false for a swing saved for replay only (free analyses used up) and for a
    /// clip no swing was found in: the video is all there is of it, so it is never removed.
    static func isDue(recorded: Date, now: Date, keepDays: Int, hasVideo: Bool, measured: Bool, hasNotes: Bool, hasDrawings: Bool) -> Bool {
        guard keepDays > 0, hasVideo, measured, !hasNotes, !hasDrawings else { return false }
        return now.timeIntervalSince(recorded) > Double(keepDays) * 86_400
    }

    /// Removing a video cannot be undone and the phone's clock can be wrong (set ahead by
    /// mistake, or on purpose), so one look is not enough: videos are removed only when they
    /// were already due on an earlier day. `firstSeenDue` is the day ("2026-12-17") something
    /// was first found due, if any; `today` is the phone's day now. Returns whether to remove
    /// now, and what to remember for next time (nil forgets).
    static func decide(anyDue: Bool, firstSeenDue: String?, today: String) -> (remove: Bool, remember: String?) {
        guard anyDue else { return (false, nil) }                   // clock put right, or nothing old
        guard let first = firstSeenDue, first <= today else { return (false, today) }
        if first == today { return (false, first) }                 // same day: keep waiting
        return (true, nil)                                          // due on two different days
    }

    static func dayKey(_ date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
