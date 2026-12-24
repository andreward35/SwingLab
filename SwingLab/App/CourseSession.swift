import Foundation
import Observation

/// One round in course mode: the course that was chosen, its holes and the wind. A fetched
/// course also goes on the phone's shelf (`CourseShelf`): for good where GolfKit's notice on
/// its answers allows, otherwise for a day so a round in play survives the app closing.
/// A course on the shelf is played with no questions asked of GolfKit but the wind.
@MainActor
@Observable
final class CourseSession {
    static let shared = CourseSession()

    enum Stage: Equatable {
        case choosing
        case loading(done: Int, of: Int)
        case playing
    }

    private(set) var stage: Stage = .choosing
    private(set) var results: [GolfKitReply.CourseFound] = []
    private(set) var searched = false
    private(set) var busy = false
    private(set) var picked: GolfKitReply.CourseFound?
    private(set) var tees: [CourseTee] = []
    private(set) var round: CourseRoundData?
    private(set) var wind: CourseWind?
    private(set) var windBusy = false
    private(set) var credits: [String] = []
    private(set) var spentMicros = 0
    private(set) var balanceMicros: Int?
    /// Holes whose map did not arrive.
    private(set) var missing: [Int] = []
    /// Courses on this iPhone, read when the course screen opens.
    private(set) var shelf: [SavedCourse] = []
    /// The shelf's copy of the round in play, when it came from or went on to the shelf.
    private(set) var saved: SavedCourse?
    /// Set only by the screenshot run: a made-up spot on the made-up course.
    private(set) var demoPosition: GeoPoint?
    var message: String?
    var holeNumber = 1
    /// Whether the card moves to the hole the golfer walks on to.
    var following = true

    @ObservationIgnored private var calls = 0
    @ObservationIgnored private var lastProblem: GolfKitReply.Problem?

    static let lastCourseKey = "courseLastId"

    /// The id of the course played last, if any. An id is all that is kept.
    var lastCourseId: String? {
        let id = UserDefaults.standard.string(forKey: Self.lastCourseKey) ?? ""
        return id.isEmpty ? nil : id
    }

    private func put<Payload: Decodable & Sendable>(_ ask: CourseAsk, _ type: Payload.Type) async -> Payload? {
        calls += 1
        switch await CourseService.send(ask, as: type) {
        case .success(let answer):
            spentMicros += answer.costMicros
            if let balance = answer.balanceMicros { balanceMicros = balance }
            return answer.payload
        case .failure(let problem):
            lastProblem = problem
            return nil
        }
    }

    private func credit(_ terms: GolfKitReply.Terms?) {
        for line in GolfKitReply.credits(terms) where !credits.contains(line) { credits.append(line) }
    }

    private var problemText: String {
        (lastProblem ?? .noAnswer).message
    }

    func search(_ text: String) async {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty, !busy else { return }
        busy = true
        message = nil
        picked = nil
        tees = []
        defer { busy = false }
        guard let found = await put(.search(wanted), GolfKitReply.Search.self) else {
            message = problemText
            return
        }
        credit(found.terms)
        results = found.results ?? []
        searched = true
    }

    /// The golfer picked a course from the list: ask which tees it has.
    func choose(_ course: GolfKitReply.CourseFound) async {
        guard !busy else { return }
        busy = true
        message = nil
        picked = course
        tees = []
        defer { busy = false }
        guard let found = await put(.tees(course: course.id), GolfKitReply.Tees.self) else {
            message = problemText
            return
        }
        credit(found.terms)
        tees = found.tees ?? []
        if tees.isEmpty { message = "GolfKit has no tee sets for this course." }
    }

    /// The course played last time, asked for again by its id.
    func chooseLast() async {
        guard let id = lastCourseId, !busy else { return }
        busy = true
        message = nil
        let found = await put(.course(id), GolfKitReply.CourseFound.self)
        busy = false
        guard let found else {
            message = problemText
            return
        }
        await choose(found)
    }

    /// Reads the shelf again. Called when the course screen opens.
    func readShelf() {
        shelf = CourseShelf.all()
    }

    /// Plays a course from the shelf: nothing is asked of GolfKit but the wind.
    func play(_ course: SavedCourse) async {
        guard !busy, !course.round.holes.isEmpty else { return }
        var mine = course
        mine.played.append(Date())
        if mine.played.count > 400 { mine.played.removeFirst(mine.played.count - 400) }
        CourseShelf.save(mine)
        saved = mine
        round = mine.round
        missing = []
        message = nil
        holeNumber = mine.round.holes[0].number
        following = true
        stage = .playing
        Diagnostics.note("Course mode: round started from the phone's own copy (\(mine.own == true ? "the golfer's own course" : mine.forGood ? "kept" : "held for the day"))")
        await refreshWind()
    }

    /// Fetches the course in play afresh, replacing the phone's copy.
    func fetchAgain() async {
        guard let current = round, current.courseId != CourseDemo.round.courseId,
              !OwnCourse.isOwn(current.courseId), !busy else { return }
        picked = GolfKitReply.CourseFound(courseId: GolfKitReply.LooseID(text: current.courseId), name: current.name)
        await start(tee: current.tee, afresh: true)
    }

    /// Adds a course the golfer typed in themselves and starts a round on it.
    func addOwn(name: String, tee: String, pars: [Int], yards: [Int?]) async {
        let made = OwnCourse.make(id: UUID().uuidString, name: name, tee: tee, pars: pars, yards: yards)
        guard !made.holes.isEmpty else { return }
        let course = SavedCourse(round: made, savedAt: Date(), forGood: true, own: true)
        CourseShelf.save(course)
        readShelf()
        Diagnostics.note("Course mode: a course of the golfer's own was added, \(made.holes.count) holes")
        await play(course)
    }

    private func keepOwn(_ changed: CourseRoundData) {
        guard var course = saved, course.own == true else { return }
        course.round = changed
        round = changed
        saved = course
        CourseShelf.save(course)
    }

    /// Puts the green of the hole on the card where the golfer is standing. Their own courses only.
    func markGreen(at point: GeoPoint, goodTo accuracy: Double?) {
        guard let current = round, OwnCourse.isOwn(current.courseId) else { return }
        keepOwn(OwnCourse.marking(green: point, hole: holeNumber, in: current))
        Diagnostics.note(String(format: "Course mode: a green was marked, position good to %.0f yards", accuracy ?? -1))
    }

    /// Puts the tee of the hole on the card where the golfer is standing. Their own courses only.
    func markTee(at point: GeoPoint, goodTo accuracy: Double?) {
        guard let current = round, OwnCourse.isOwn(current.courseId) else { return }
        keepOwn(OwnCourse.marking(tee: point, hole: holeNumber, in: current))
        Diagnostics.note(String(format: "Course mode: a tee was marked, position good to %.0f yards", accuracy ?? -1))
    }

    /// Takes a course off the shelf.
    func forget(_ course: SavedCourse) {
        CourseShelf.remove(course)
        if saved?.id == course.id { saved = nil }
        readShelf()
    }

    private func fetchHole(_ number: Int, course: String, tee: CourseTee) async -> (hole: CourseHole, keep: Bool)? {
        async let mapped = put(.hole(number, course: course, tee: tee), GolfKitReply.Hole.self)
        async let sand = put(.bunkers(hole: number, course: course), GolfKitReply.Hazards.self)
        async let wet = put(.water(hole: number, course: course), GolfKitReply.Hazards.self)
        let (answer, bunkers, water) = await (mapped, sand, wet)
        guard let answer else { return nil }
        credit(answer.terms)
        credit(bunkers?.terms)
        credit(water?.terms)
        var hole = answer.made(number: number)
        let sandFound = bunkers?.made(fallback: .bunker) ?? []
        let wetFound = water?.made(fallback: .water) ?? []
        hole.hazards = sandFound + wetFound
        guard hole.playLine.count >= 2 else { return nil }
        // Kept for good only if every answer that went into the hole says it may be, and
        // none was missing (a hazard answer that never arrived is not "no hazards").
        let keep = CourseKeeping.mayKeepHole(answer.terms) && bunkers != nil && water != nil
            && CourseKeeping.mayKeepHazards(bunkers?.terms, count: sandFound.count)
            && CourseKeeping.mayKeepHazards(water?.terms, count: wetFound.count)
        return (hole, keep)
    }

    /// Fetches every hole for the chosen tees, once. After this the yardages need no signal.
    func start(tee: CourseTee, afresh: Bool = false) async {
        guard let course = picked, !busy else { return }
        // The phone's own copy, when there is one that is not due to be fetched again.
        if !afresh, let onShelf = CourseShelf.find(course: course.id, tee: tee), onShelf.use(now: Date()) == .use {
            await play(onShelf)
            return
        }
        let before = CourseShelf.find(course: course.id, tee: tee)
        busy = true
        message = nil
        defer { busy = false }
        let began = Date()
        calls = 0
        guard let listed = await put(.holes(course: course.id, tee: tee), GolfKitReply.HoleList.self) else {
            message = problemText
            return
        }
        credit(listed.terms)
        let numbers = listed.numbers
        guard !numbers.isEmpty else {
            message = "GolfKit has no holes mapped for this course."
            Diagnostics.note("Course mode: the chosen course has no mapped holes")
            return
        }
        stage = .loading(done: 0, of: numbers.count)
        var holes: [CourseHole] = []
        var failed: [Int] = []
        var keepable = 0
        for (index, number) in numbers.enumerated() {
            if let got = await fetchHole(number, course: course.id, tee: tee) {
                holes.append(got.hole)
                if got.keep { keepable += 1 }
            } else {
                failed.append(number)
            }
            stage = .loading(done: index + 1, of: numbers.count)
        }
        let seconds = Date().timeIntervalSince(began)
        let withHazards = holes.filter { !$0.hazards.isEmpty }.count
        Diagnostics.note(String(format: "Course mode: round fetched, %d of %d holes, %d with hazards mapped, %d questions, %.0f s",
                                holes.count, numbers.count, withHazards, calls, seconds))
        guard !holes.isEmpty else {
            stage = round == nil ? .choosing : .playing
            message = problemText
            return
        }
        let fetched = CourseRoundData(courseId: course.id, name: course.name, tee: tee, holes: holes)
        round = fetched
        missing = failed
        // On to the shelf, if the whole course arrived: for good where every answer allowed
        // it, otherwise for the day.
        if failed.isEmpty {
            let forGood = keepable == holes.count
            let copy = SavedCourse(round: fetched, savedAt: Date(), forGood: forGood, played: (before?.played ?? []) + [Date()])
            CourseShelf.save(copy)
            saved = copy
            Diagnostics.note("Course mode: course \(forGood ? "kept on the phone" : "held for the day"), \(keepable) of \(holes.count) holes may be kept")
        } else {
            saved = nil
        }
        readShelf()
        holeNumber = holes[0].number
        following = true
        stage = .playing
        UserDefaults.standard.set(course.id, forKey: Self.lastCourseKey)
        if !failed.isEmpty {
            message = "\(failed.count) hole\(failed.count == 1 ? "" : "s") did not arrive. Try again when the phone has a signal."
        }
        await refreshWind()
    }

    /// Asks again for the holes that did not arrive.
    func fetchMissing() async {
        guard var current = round, !missing.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        var still: [Int] = []
        for number in missing {
            if let got = await fetchHole(number, course: current.courseId, tee: current.tee) {
                current.holes.append(got.hole)
            } else {
                still.append(number)
            }
        }
        current.holes.sort { $0.number < $1.number }
        round = current
        missing = still
        message = still.isEmpty ? nil : problemText
        Diagnostics.note("Course mode: asked again for missing holes, \(still.count) still missing")
    }

    func refreshWind() async {
        // Only a course fetched from GolfKit, and only with a key: a course of the golfer's
        // own never causes anything to be sent.
        guard let current = round, current.courseId != CourseDemo.round.courseId,
              !OwnCourse.isOwn(current.courseId), CourseKey.isSet, !windBusy else { return }
        windBusy = true
        defer { windBusy = false }
        guard let answer = await put(.wind(course: current.courseId), GolfKitReply.Wind.self) else {
            Diagnostics.note("Course mode: no wind reading")
            return
        }
        credit(answer.terms)
        if let reading = answer.made { wind = reading }
    }

    /// Moves the card a hole forward or back, and stops it following the golfer.
    func step(_ by: Int) {
        guard let round else { return }
        let numbers = round.holes.map { $0.number }
        guard let at = numbers.firstIndex(of: holeNumber) else {
            holeNumber = numbers.first ?? 1
            return
        }
        let next = min(max(at + by, 0), numbers.count - 1)
        holeNumber = numbers[next]
        following = false
    }

    /// Ends the round. A course on the shelf stays there.
    func end() {
        if round != nil {
            Diagnostics.note("Course mode: round ended, \(spentMicros) millionths of a dollar used")
        }
        stage = .choosing
        round = nil
        saved = nil
        wind = nil
        results = []
        searched = false
        picked = nil
        tees = []
        credits = []
        missing = []
        message = nil
        spentMicros = 0
        demoPosition = nil
        holeNumber = 1
        following = true
        readShelf()
    }

    /// The screenshot run's made-up course, with nothing asked of anyone.
    func showDemo() {
        round = CourseDemo.round
        wind = CourseDemo.wind
        demoPosition = CourseDemo.position
        holeNumber = 1
        following = true
        stage = .playing
    }
}
