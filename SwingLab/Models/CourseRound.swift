import Foundation

// Course mode ("On the course"): what the golfer is dealing with on the hole they are standing
// on. The course's holes come from GolfKit (Grassy's course data) once, when the round starts;
// every yardage is then worked out here, on the phone, from the phone's own position. The
// position is never sent: `CourseAsk` is every question the app can put, and none has a field
// for it (the tests hold that, and the privacy check holds the file that sends them).
//
// Left and right in this file are sides of the hole as it is played, the same for either
// hand, so they are said plainly. Nothing here is a verdict or a club to hit.

/// A point on the ground.
struct GeoPoint: Equatable, Sendable, Codable {
    var latitude: Double
    var longitude: Double
}

/// A position measured from a spot nearby, in yards: east and north of it.
struct FlatPoint: Equatable, Sendable {
    var x: Double
    var y: Double

    static func - (a: FlatPoint, b: FlatPoint) -> FlatPoint { FlatPoint(x: a.x - b.x, y: a.y - b.y) }
    var length: Double { (x * x + y * y).squareRoot() }
}

enum Geo {
    /// The earth's mean radius, in yards.
    static let earthYards = 6_371_008.8 / 0.9144

    /// Yards between two points over the ground.
    static func yards(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthYards * asin(min(1, h.squareRoot()))
    }

    /// The compass direction from one point to another: 0 is north, 90 east.
    static func bearing(from a: GeoPoint, to b: GeoPoint) -> Double {
        let p = flat(b, around: a)
        let degrees = atan2(p.x, p.y) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    /// A point as yards east and north of `origin`. Good to well under a yard across one hole.
    static func flat(_ p: GeoPoint, around origin: GeoPoint) -> FlatPoint {
        let x = (p.longitude - origin.longitude) * .pi / 180 * cos(origin.latitude * .pi / 180) * earthYards
        let y = (p.latitude - origin.latitude) * .pi / 180 * earthYards
        return FlatPoint(x: x, y: y)
    }
}

/// A bunker or a stretch of water, as its outline.
struct CourseHazard: Equatable, Sendable, Codable {
    enum Kind: String, Sendable, Codable { case bunker, water }
    var kind: Kind
    var outline: [GeoPoint]
}

/// One hole as mapped: where it starts, where the green is and the line it is played along.
struct CourseHole: Equatable, Sendable, Codable {
    var number: Int
    var par: Int?
    /// The length on the chosen tee's scorecard.
    var cardYards: Int?
    var tee: GeoPoint?
    var greenCenter: GeoPoint?
    var greenFront: GeoPoint?
    var greenBack: GeoPoint?
    /// Tee to green, with a point at each bend.
    var line: [GeoPoint] = []
    var hazards: [CourseHazard] = []

    /// The line to measure along: the mapped one, else tee straight to green.
    var playLine: [GeoPoint] {
        if line.count >= 2 { return line }
        if let tee, let greenCenter { return [tee, greenCenter] }
        return line
    }
}

/// A tee set, as GolfKit names it.
struct CourseTee: Equatable, Sendable, Codable, Identifiable {
    var name: String
    var gender: String?

    var id: String { name + "/" + (gender ?? "") }

    /// How it reads in the list: two sets can share a colour.
    var title: String {
        switch gender {
        case "M": return name + " (men's card)"
        case "F": return name + " (women's card)"
        default: return name
        }
    }
}

/// A round's worth of course. Held in memory while it is played; whether it may also be kept
/// on the phone is `CourseKeeping`'s business.
struct CourseRoundData: Equatable, Sendable, Codable {
    var courseId: String
    var name: String
    var tee: CourseTee
    var holes: [CourseHole]

    var totalPar: Int? {
        let pars = holes.compactMap { $0.par }
        return pars.count == holes.count && !pars.isEmpty ? pars.reduce(0, +) : nil
    }

    var totalYards: Int? {
        let yards = holes.compactMap { $0.cardYards }
        return yards.count == holes.count && !yards.isEmpty ? yards.reduce(0, +) : nil
    }

    func hole(_ number: Int) -> CourseHole? { holes.first { $0.number == number } }
}

/// The wind over the course when it was last asked for.
struct CourseWind: Equatable, Sendable {
    var speedMph: Double
    var gustMph: Double?
    /// The compass direction it blows from.
    var fromDegrees: Double
    /// The course's own clock time of the reading, "10:30".
    var asOf: String?
}

/// One hazard seen from where the golfer stands.
struct HazardReading: Equatable, Sendable, Identifiable {
    enum Side: String, Sendable { case left, right, middle }
    var kind: CourseHazard.Kind
    var side: Side
    /// Yards to its near edge.
    var reach: Int
    /// Yards to clear its far edge.
    var carry: Int

    var id: String { "\(kind.rawValue)-\(side.rawValue)-\(reach)-\(carry)" }

    var line: String {
        let what = kind == .bunker ? "Bunker" : "Water"
        let whereItIs: String
        switch side {
        case .left: whereItIs = "left"
        case .right: whereItIs = "right"
        case .middle: whereItIs = "in the line of play"
        }
        return "\(what), \(whereItIs): \(reach) to reach, \(carry) to carry"
    }
}

/// What the card shows for a hole from one spot.
struct HoleReading: Equatable, Sendable {
    var toCenter: Int?
    var toFront: Int?
    var toBack: Int?
    /// Yards to where the hole bends, when a bend lies ahead.
    var toCorner: Int?
    var bendsLeft = false
    var hazards: [HazardReading] = []
    /// How far the golfer is from the line the hole is played along.
    var offLine: Int = 0
    /// The compass direction of the next shot: at the bend when one lies ahead, else the green.
    var shotBearing: Double?

    var cornerLine: String? {
        guard let toCorner else { return nil }
        return "Bends \(bendsLeft ? "left" : "right") in \(toCorner) yards"
    }
}

/// Wind as it meets one shot.
struct WindOnShot: Equatable, Sendable {
    /// Miles an hour against the shot; negative is helping.
    var against: Double
    /// Miles an hour across it from the right; negative is from the left.
    var fromRight: Double
    var line: String
}

enum CourseMaths {
    /// A hole further than this from the golfer is not the hole they are on.
    static let onHoleWithin = 150.0
    /// The golfer stays on the hole they were on unless another is this much nearer.
    static let switchMargin = 30.0
    /// A change of direction smaller than this is not called a bend.
    static let bendDegrees = 15.0
    /// A kink this close to the green is the walk on to it, not a dogleg.
    static let bendClearOfGreen = 40.0
    /// A hazard this close to the line is "in the line of play", not left or right of it.
    static let middleWithin = 8.0
    /// Under this the wind is called calm.
    static let calmMph = 3.0

    private struct OnLine {
        var along: Double       // yards from the tee along the line
        var off: Double         // yards from the line
        var side: Double        // positive to the left of the line as it is played
    }

    private static func flatLine(_ hole: CourseHole, around origin: GeoPoint) -> [FlatPoint] {
        hole.playLine.map { Geo.flat($0, around: origin) }
    }

    /// Where a point sits against a line of several straight pieces.
    private static func project(_ p: FlatPoint, onto line: [FlatPoint]) -> OnLine? {
        guard line.count >= 2 else { return nil }
        var best: OnLine?
        var walked = 0.0
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1]
            let d = b - a
            let length = d.length
            guard length > 0.01 else { continue }
            let v = p - a
            let t = max(0, min(1, (v.x * d.x + v.y * d.y) / (length * length)))
            let nearest = FlatPoint(x: a.x + d.x * t, y: a.y + d.y * t)
            let off = (p - nearest).length
            if best == nil || off < (best?.off ?? .infinity) {
                best = OnLine(along: walked + length * t, off: off, side: (d.x * v.y - d.y * v.x) / length)
            }
            walked += length
        }
        return best
    }

    /// How far a spot is from a hole's line of play, in yards.
    static func distance(from position: GeoPoint, toLineOf hole: CourseHole) -> Double? {
        project(FlatPoint(x: 0, y: 0), onto: flatLine(hole, around: position))?.off
    }

    /// The hole the golfer is on. They stay on `current` unless another hole is clearly
    /// nearer (a green and the next tee sit side by side), and are on none when far from all.
    static func holeNumber(at position: GeoPoint, in holes: [CourseHole], current: Int?) -> Int? {
        var nearest: (number: Int, off: Double)?
        var currentOff: Double?
        for hole in holes {
            guard let off = distance(from: position, toLineOf: hole) else { continue }
            if hole.number == current { currentOff = off }
            if nearest == nil || off < (nearest?.off ?? .infinity) { nearest = (hole.number, off) }
        }
        guard let nearest, nearest.off <= onHoleWithin else { return nil }
        if let current, let currentOff, currentOff <= onHoleWithin, currentOff <= nearest.off + switchMargin {
            return current
        }
        return nearest.number
    }

    /// Whether the golfer is at this course at all: on one of its holes, or within a long
    /// hole's length of one of its greens (a course of the golfer's own may have no lines).
    static func isAt(_ position: GeoPoint, _ round: CourseRoundData) -> Bool {
        if holeNumber(at: position, in: round.holes, current: nil) != nil { return true }
        return round.holes.contains { hole in
            hole.greenCenter.map { Geo.yards(position, $0) <= 800 } ?? false
        }
    }

    /// Everything the card shows for a hole from where the golfer stands.
    static func reading(from position: GeoPoint, on hole: CourseHole) -> HoleReading {
        var out = HoleReading()
        if let c = hole.greenCenter { out.toCenter = Int(Geo.yards(position, c).rounded()) }
        if let f = hole.greenFront { out.toFront = Int(Geo.yards(position, f).rounded()) }
        if let b = hole.greenBack { out.toBack = Int(Geo.yards(position, b).rounded()) }

        // Everything else is measured on a flat map of the hole with the golfer at its middle.
        let line = flatLine(hole, around: position)
        let here = FlatPoint(x: 0, y: 0)
        let me = project(here, onto: line)
        out.offLine = Int((me?.off ?? 0).rounded())

        // The first real bend still ahead.
        var aim: FlatPoint? = hole.greenCenter.map { Geo.flat($0, around: position) }
        if line.count >= 3, let me {
            var walked = 0.0
            let total = zip(line, line.dropFirst()).reduce(0.0) { $0 + ($1.1 - $1.0).length }
            for i in 1..<(line.count - 1) {
                let into = line[i] - line[i - 1], out2 = line[i + 1] - line[i]
                walked += into.length
                guard into.length > 0.01, out2.length > 0.01 else { continue }
                let cross = into.x * out2.y - into.y * out2.x
                let dot = into.x * out2.x + into.y * out2.y
                let turn = atan2(cross, dot) * 180 / .pi
                guard abs(turn) >= bendDegrees, total - walked >= bendClearOfGreen, walked > me.along + 20 else { continue }
                out.toCorner = Int(line[i].length.rounded())
                out.bendsLeft = turn > 0
                aim = line[i]
                break
            }
        }
        if let aim, aim.length > 1 {
            let degrees = atan2(aim.x, aim.y) * 180 / .pi
            out.shotBearing = degrees < 0 ? degrees + 360 : degrees
        }

        // Hazards between here and the green, nearest first.
        let limit = Double(out.toCenter ?? 700) + 30
        for hazard in hole.hazards where !hazard.outline.isEmpty {
            let points = hazard.outline.map { Geo.flat($0, around: position) }
            let distances = points.map { $0.length }
            guard let reach = distances.min(), let carry = distances.max(), reach <= limit else { continue }
            let middle = FlatPoint(x: points.map { $0.x }.reduce(0, +) / Double(points.count),
                                   y: points.map { $0.y }.reduce(0, +) / Double(points.count))
            guard let there = project(middle, onto: line) else { continue }
            // Behind the golfer along the hole: already played past.
            if let me, there.along < me.along - 5 { continue }
            // Standing in it.
            if reach < 3 { continue }
            let side: HazardReading.Side = abs(there.side) <= middleWithin ? .middle : (there.side > 0 ? .left : .right)
            out.hazards.append(HazardReading(kind: hazard.kind, side: side,
                                             reach: Int(reach.rounded()), carry: Int(carry.rounded())))
        }
        out.hazards.sort { $0.reach < $1.reach }
        return out
    }

    /// The card for a hole before the phone knows where it is: measured from the tee.
    static func readingFromTee(of hole: CourseHole) -> HoleReading? {
        guard let start = hole.tee ?? hole.playLine.first else { return nil }
        return reading(from: start, on: hole)
    }

    /// The wind against one shot, and how the card says it.
    static func wind(_ wind: CourseWind, onShotToward bearing: Double) -> WindOnShot {
        let angle = (wind.fromDegrees - bearing) * .pi / 180
        let against = wind.speedMph * cos(angle)
        let fromRight = wind.speedMph * sin(angle)
        let speed = Int(wind.speedMph.rounded())
        var text: String
        if wind.speedMph < calmMph {
            text = "Calm"
        } else {
            let alongWord = against > 0 ? "into" : "helping"
            let acrossWord = fromRight > 0 ? "from the right" : "from the left"
            if abs(against) >= 2 * abs(fromRight) {
                text = "\(speed) mph \(alongWord)"
            } else if abs(fromRight) >= 2 * abs(against) {
                text = "\(speed) mph across, \(acrossWord)"
            } else {
                text = "\(speed) mph \(alongWord), \(acrossWord)"
            }
        }
        if let gust = wind.gustMph, gust >= wind.speedMph + 5 {
            text += ", gusts \(Int(gust.rounded()))"
        }
        return WindOnShot(against: against, fromRight: fromRight, line: text)
    }

    /// What to say about how well the phone knows where it is. Nothing when it is good enough.
    static func gpsNote(accuracyYards: Double?) -> String? {
        guard let accuracyYards else { return "Waiting for the phone to find where you are." }
        if accuracyYards <= 10 { return nil }
        if accuracyYards <= 40 { return "The phone's position is good to about \(Int(accuracyYards.rounded())) yards just now." }
        return "The phone's position is rough just now (about \(Int(accuracyYards.rounded())) yards), so are the yardages."
    }

    /// The golfer's own game beside the hole: shown as a reminder, never a prediction.
    static func gameLines(choice: PracticeChoice, lastSession: String?) -> [String] {
        var lines: [String] = []
        if case .miss(let miss) = choice {
            lines.append("The miss you are working on: \(miss.title.lowercased()).")
        }
        if let lastSession, !lastSession.isEmpty {
            lines.append("Your last range session: \(lastSession)")
        }
        return lines
    }

    /// What a round has cost so far, in the account's own money.
    static func costLine(spentMicros: Int, balanceMicros: Int?) -> String {
        func money(_ micros: Int) -> String {
            let cents = Double(micros) / 10_000
            return cents < 100 ? String(format: "%.1f cents", cents) : String(format: "$%.2f", cents / 100)
        }
        var text = "This round has used about \(money(spentMicros)) of your GolfKit balance"
        if let balanceMicros { text += " (\(money(balanceMicros)) left)" }
        return text + "."
    }
}

/// A question the app puts to GolfKit. These are all of them: a course by name, then things
/// about the course that was chosen. None carries where the golfer is.
struct CourseAsk: Equatable, Sendable {
    enum Value: Equatable, Sendable, Encodable {
        case text(String)
        case number(Int)

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .text(let text): try container.encode(text)
            case .number(let number): try container.encode(number)
            }
        }
    }

    var tool: String
    var fields: [String: Value]

    /// Every field name a question may carry.
    static let allowedFields: Set<String> = ["query", "limit", "courseId", "tee", "gender", "hole", "hours"]

    static func search(_ text: String) -> CourseAsk {
        CourseAsk(tool: "search_courses", fields: ["query": .text(String(text.prefix(120))), "limit": .number(10)])
    }

    static func course(_ course: String) -> CourseAsk {
        CourseAsk(tool: "get_course", fields: ["courseId": .text(course)])
    }

    /// Which holes are mapped, for the chosen tee.
    static func holes(course: String, tee: CourseTee) -> CourseAsk {
        var fields: [String: Value] = ["courseId": .text(course), "tee": .text(tee.name)]
        if let gender = tee.gender { fields["gender"] = .text(gender) }
        return CourseAsk(tool: "list_holes", fields: fields)
    }

    static func tees(course: String) -> CourseAsk {
        CourseAsk(tool: "list_tees", fields: ["courseId": .text(course)])
    }

    static func hole(_ number: Int, course: String, tee: CourseTee) -> CourseAsk {
        var fields: [String: Value] = ["courseId": .text(course), "hole": .number(number), "tee": .text(tee.name)]
        if let gender = tee.gender { fields["gender"] = .text(gender) }
        return CourseAsk(tool: "get_hole", fields: fields)
    }

    static func bunkers(hole number: Int, course: String) -> CourseAsk {
        CourseAsk(tool: "get_bunkers", fields: ["courseId": .text(course), "hole": .number(number)])
    }

    static func water(hole number: Int, course: String) -> CourseAsk {
        CourseAsk(tool: "get_water", fields: ["courseId": .text(course), "hole": .number(number)])
    }

    static func wind(course: String) -> CourseAsk {
        CourseAsk(tool: "get_wind", fields: ["courseId": .text(course), "hours": .number(1)])
    }

    /// The question as it is sent.
    var body: Data {
        (try? JSONEncoder().encode(fields)) ?? Data("{}".utf8)
    }
}

/// GolfKit's answers, read leniently: a field that is missing or of another shape is left
/// empty, not an error.
enum GolfKitReply {
    struct Usage: Decodable, Equatable, Sendable {
        var costMicros: Int?
        var balanceMicros: Int?
    }

    struct Failure: Decodable, Equatable, Sendable {
        var code: String?
        var message: String?
    }

    /// A credit the terms ask to be shown beside the data: a sentence, or an object with one.
    struct Credit: Decodable, Equatable, Sendable {
        var text: String

        private enum Keys: String, CodingKey { case text }

        init(from decoder: Decoder) throws {
            if let plain = try? decoder.singleValueContainer().decode(String.self) {
                text = plain
            } else {
                let container = try decoder.container(keyedBy: Keys.self)
                text = (try? container.decode(String.self, forKey: .text)) ?? ""
            }
        }
    }

    /// What GolfKit says may be kept from one answer (its terms, section 5.6).
    struct Retain: Decodable, Equatable, Sendable {
        var allowed: Bool?
        var fields: [String]?
        var courseShapes: Bool?
    }

    struct Licence: Decodable, Equatable, Sendable {
        var retain: Retain?
    }

    struct Terms: Decodable, Equatable, Sendable {
        var odbl: Credit?
        var weather: Credit?
        var licence: Licence?

        private enum Keys: String, CodingKey { case odbl, weather, licence }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            odbl = try? container.decode(Credit.self, forKey: .odbl)
            weather = try? container.decode(Credit.self, forKey: .weather)
            licence = try? container.decode(Licence.self, forKey: .licence)
        }
    }

    /// An id that arrives as text or as a number.
    struct LooseID: Decodable, Equatable, Sendable {
        var text: String

        init(text: String) { self.text = text }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                text = string
            } else {
                text = String(try container.decode(Int.self))
            }
        }
    }

    struct CourseFound: Decodable, Equatable, Sendable, Identifiable {
        var courseId: LooseID
        var name: String
        var city: String?
        var state: String?
        var country: String?
        var access: String?
        var holeGeometryAvailable: Bool?

        private enum CodingKeys: String, CodingKey {
            case courseId = "id", name, city, state, country, access, holeGeometryAvailable
        }

        var id: String { courseId.text }

        /// Where it is and who may play it, on one line.
        var detail: String {
            var place = [city, state?.replacingOccurrences(of: "CA-", with: "").replacingOccurrences(of: "GB-", with: ""), country]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
            if let access, !access.isEmpty { place += place.isEmpty ? access : " · " + access }
            return place
        }
    }

    struct Search: Decodable, Sendable {
        var terms: Terms?
        var results: [CourseFound]?
    }

    struct HoleListed: Decodable, Sendable {
        var number: Int?
    }

    struct HoleList: Decodable, Sendable {
        var terms: Terms?
        var holes: [HoleListed]?

        /// The mapped holes' numbers, in order.
        var numbers: [Int] {
            Array(Set((holes ?? []).compactMap { $0.number }.filter { $0 >= 1 && $0 <= 36 })).sorted()
        }
    }

    struct Tees: Decodable, Sendable {
        var terms: Terms?
        var tees: [CourseTee]?
    }

    struct Green: Decodable, Equatable, Sendable {
        var front: GeoPoint?
        var center: GeoPoint?
        var back: GeoPoint?
    }

    struct Hole: Decodable, Sendable {
        var terms: Terms?
        var hole: Int?
        var par: Int?
        var yards: Int?
        var tee: GeoPoint?
        var green: Green?
        var centerline: [GeoPoint]?

        func made(number: Int) -> CourseHole {
            CourseHole(number: number, par: par, cardYards: yards, tee: tee,
                       greenCenter: green?.center, greenFront: green?.front, greenBack: green?.back,
                       line: centerline ?? [])
        }
    }

    /// An outline on the map: one shape, or several under one name. Pairs are east then north.
    struct Shape: Decodable, Sendable {
        var outlines: [[GeoPoint]] = []

        private enum Keys: String, CodingKey { case type, coordinates }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            let type = (try? container.decode(String.self, forKey: .type)) ?? ""
            func points(_ ring: [[Double]]) -> [GeoPoint] {
                ring.compactMap { $0.count >= 2 ? GeoPoint(latitude: $0[1], longitude: $0[0]) : nil }
            }
            if type == "Polygon", let rings = try? container.decode([[[Double]]].self, forKey: .coordinates) {
                if let outer = rings.first { outlines = [points(outer)] }
            } else if type == "MultiPolygon", let many = try? container.decode([[[[Double]]]].self, forKey: .coordinates) {
                outlines = many.compactMap { $0.first }.map(points)
            }
        }
    }

    struct FeatureFacts: Decodable, Sendable {
        var kind: String?
    }

    struct Feature: Decodable, Sendable {
        var geometry: Shape?
        var properties: FeatureFacts?
    }

    struct FeatureList: Decodable, Sendable {
        var features: [Feature]?
    }

    struct Hazards: Decodable, Sendable {
        var terms: Terms?
        var features: FeatureList?

        /// The hazards drawn, each as one outline. `fallback` is what the question asked for.
        func made(fallback: CourseHazard.Kind) -> [CourseHazard] {
            var out: [CourseHazard] = []
            for feature in features?.features ?? [] {
                let kind = feature.properties?.kind.flatMap { CourseHazard.Kind(rawValue: $0) } ?? fallback
                for outline in feature.geometry?.outlines ?? [] where outline.count >= 3 {
                    out.append(CourseHazard(kind: kind, outline: outline))
                }
            }
            return out
        }
    }

    struct WindNow: Decodable, Sendable {
        var localTime: String?
        var speedMph: Double?
        var gustMph: Double?
        var directionFromDeg: Double?
    }

    struct Wind: Decodable, Sendable {
        var terms: Terms?
        var current: WindNow?

        var made: CourseWind? {
            guard let now = current, let speed = now.speedMph, let from = now.directionFromDeg else { return nil }
            // "2026-12-24T10:30-05:00": the course's own clock, hours and minutes.
            var clock: String?
            if let stamp = now.localTime, let t = stamp.firstIndex(of: "T") {
                let rest = stamp[stamp.index(after: t)...]
                if rest.count >= 5 { clock = String(rest.prefix(5)) }
            }
            return CourseWind(speedMph: speed, gustMph: now.gustMph, fromDegrees: from, asOf: clock)
        }
    }

    struct Envelope<Payload: Decodable>: Decodable {
        var data: Payload?
        var error: Failure?
        var usage: Usage?
    }

    enum Problem: Error, Equatable, Sendable {
        /// No answer came back at all.
        case noAnswer
        /// GolfKit refused: the key, the balance, or the question.
        case refused(code: String, status: Int)
        /// An answer the app could not read.
        case unreadable(status: Int)

        /// What the golfer is told.
        var message: String {
            switch self {
            case .noAnswer:
                return "No answer from GolfKit. Check the phone has a signal and try again."
            case .refused(let code, let status):
                if status == 401 || code == "unauthorized" { return "GolfKit did not accept the key. Check it in Settings." }
                if status == 402 || code.contains("balance") || code.contains("payment") { return "The GolfKit balance has run out." }
                if status == 429 || code == "rate_limited" { return "GolfKit asked the app to slow down. Try again in a minute." }
                if status == 404 || code == "not_found" { return "GolfKit has nothing for that." }
                return "GolfKit could not answer (\(code.isEmpty ? String(status) : code))."
            case .unreadable:
                return "GolfKit's answer could not be read. The app may need an update."
            }
        }
    }

    struct Answer<Payload: Sendable>: Sendable {
        var payload: Payload
        var costMicros: Int
        var balanceMicros: Int?
    }

    /// Reads one answer. `status` is the web server's own code (200 when all is well).
    static func read<Payload: Decodable & Sendable>(_ type: Payload.Type, from data: Data,
                                                    status: Int) -> Result<Answer<Payload>, Problem> {
        guard let envelope = try? JSONDecoder().decode(Envelope<Payload>.self, from: data) else {
            // A refusal may still be readable when the answer itself is not.
            if let refusal = try? JSONDecoder().decode(Envelope<Usage>.self, from: data), let error = refusal.error {
                return .failure(.refused(code: error.code ?? "", status: status))
            }
            return .failure(.unreadable(status: status))
        }
        if let error = envelope.error {
            return .failure(.refused(code: error.code ?? "", status: status))
        }
        guard status >= 200 && status < 300, let payload = envelope.data else {
            return .failure(.unreadable(status: status))
        }
        return .success(Answer(payload: payload, costMicros: envelope.usage?.costMicros ?? 0,
                               balanceMicros: envelope.usage?.balanceMicros))
    }

    /// The credits an answer asks to be shown.
    static func credits(_ terms: Terms?) -> [String] {
        [terms?.odbl?.text, terms?.weather?.text].compactMap { $0 }.filter { !$0.isEmpty }
    }
}

/// Whether a fetched course may stay on the phone, and for how long.
///
/// GolfKit's terms let its answers be shown, and kept only two ways: for up to a day, to
/// serve the round being played; and for good, where an answer's own notice says so (a
/// course the golfer picked in the app, and only the parts the notice allows). The app
/// follows the notice on each answer and never decides for itself. Nothing is fetched in
/// the background to be kept: a course is only ever fetched because the golfer chose it.
enum CourseKeeping {
    /// A course kept for the round in play is thrown away after this long.
    static let roundHours = 24.0
    /// A course kept for good is fetched afresh the next time it is chosen once this old.
    static let refreshAfterDays = 365.0

    /// Whether a hole's answer (its line, tee, green, par and yards) may be kept for good.
    static func mayKeepHole(_ terms: GolfKitReply.Terms?) -> Bool {
        guard let retain = terms?.licence?.retain, retain.allowed == true else { return false }
        if retain.courseShapes == true { return true }
        let fields = Set(retain.fields ?? [])
        return fields.isSuperset(of: ["centerline", "green"])
    }

    /// Whether a hole's bunkers or water may be kept for good. An answer with nothing in it
    /// has nothing to keep.
    static func mayKeepHazards(_ terms: GolfKitReply.Terms?, count: Int) -> Bool {
        if count == 0 { return true }
        guard let retain = terms?.licence?.retain, retain.allowed == true else { return false }
        return retain.courseShapes == true || (retain.fields ?? []).contains("features")
    }

    /// The name a course's file goes by: its id and tee set, letters and digits only.
    static func fileName(course: String, tee: CourseTee) -> String {
        let raw = course + "-" + tee.name + "-" + (tee.gender ?? "")
        return String(raw.map { $0.isLetter || $0.isNumber ? $0 : "-" }) + ".json"
    }
}

/// A course the golfer set up themselves: par and yards typed from the club's card, and each
/// green (and tee, if they like) marked once by standing on it. Nothing about it comes from
/// anywhere but the golfer and the phone, and nothing about it is ever sent.
enum OwnCourse {
    static let prefix = "own-"

    static func isOwn(_ courseId: String) -> Bool { courseId.hasPrefix(prefix) }

    /// A new course from what was typed. `yards` may have gaps.
    static func make(id: String, name: String, tee: String, pars: [Int], yards: [Int?]) -> CourseRoundData {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTee = tee.trimmingCharacters(in: .whitespacesAndNewlines)
        var holes: [CourseHole] = []
        for (index, par) in pars.enumerated() {
            let length = index < yards.count ? yards[index] : nil
            holes.append(CourseHole(number: index + 1, par: min(max(par, 3), 6),
                                    cardYards: length.flatMap { $0 > 0 && $0 < 1000 ? $0 : nil }))
        }
        return CourseRoundData(courseId: prefix + id, name: cleanName.isEmpty ? "My course" : cleanName,
                               tee: CourseTee(name: cleanTee.isEmpty ? "My tees" : cleanTee, gender: nil), holes: holes)
    }

    /// The course with one hole's green put where the golfer is standing.
    static func marking(green point: GeoPoint, hole number: Int, in round: CourseRoundData) -> CourseRoundData {
        var out = round
        if let at = out.holes.firstIndex(where: { $0.number == number }) { out.holes[at].greenCenter = point }
        return out
    }

    /// The course with one hole's tee put where the golfer is standing.
    static func marking(tee point: GeoPoint, hole number: Int, in round: CourseRoundData) -> CourseRoundData {
        var out = round
        if let at = out.holes.firstIndex(where: { $0.number == number }) { out.holes[at].tee = point }
        return out
    }

    /// How many greens have been marked so far.
    static func greensMarked(_ round: CourseRoundData) -> Int {
        round.holes.filter { $0.greenCenter != nil }.count
    }
}

/// A course on the phone's shelf.
struct SavedCourse: Equatable, Sendable, Codable, Identifiable {
    var round: CourseRoundData
    var savedAt: Date
    /// False when it is only being held for the round in play.
    var forGood: Bool
    /// True for a course the golfer typed and marked themselves: theirs, kept until removed.
    var own: Bool?
    /// When the golfer started a round on it: the record the terms ask for, dates only.
    var played: [Date] = []

    var id: String { fileName }
    var fileName: String { CourseKeeping.fileName(course: round.courseId, tee: round.tee) }

    enum Use: Equatable { case use, fetchAgain, discard }

    /// What to do with it when the golfer picks the course again, or when the app tidies up.
    func use(now: Date) -> Use {
        if own == true { return .use }
        let age = now.timeIntervalSince(savedAt)
        if forGood { return age > CourseKeeping.refreshAfterDays * 86_400 ? .fetchAgain : .use }
        return age > CourseKeeping.roundHours * 3600 || age < -3600 ? .discard : .use
    }
}

/// A made-up course of three holes, for the screenshot run and the tests. Not a real place.
enum CourseDemo {
    private static func point(_ east: Double, _ north: Double) -> GeoPoint {
        // Yards east and north of a spot in open sea.
        let lat0 = 10.0
        return GeoPoint(latitude: lat0 + north / Geo.earthYards * 180 / .pi,
                        longitude: -30 + east / (Geo.earthYards * cos(lat0 * .pi / 180)) * 180 / .pi)
    }

    private static func box(_ east: Double, _ north: Double, _ half: Double) -> [GeoPoint] {
        [point(east - half, north - half), point(east + half, north - half),
         point(east + half, north + half), point(east - half, north + half)]
    }

    static let tee = CourseTee(name: "White", gender: "M")

    static let round: CourseRoundData = {
        // Hole 1: 400 yards, north 250 then bending left. A bunker left of the corner, water
        // short and right of the green.
        let one = CourseHole(number: 1, par: 4, cardYards: 395, tee: point(0, 0),
                             greenCenter: point(-106, 356), greenFront: point(-99, 349), greenBack: point(-113, 363),
                             line: [point(0, 0), point(0, 250), point(-106, 356)],
                             hazards: [CourseHazard(kind: .bunker, outline: box(-25, 230, 8)),
                                       CourseHazard(kind: .water, outline: box(-60, 345, 12))])
        // Hole 2: a straight 150-yard par 3 heading east, a bunker in front of the green.
        let two = CourseHole(number: 2, par: 3, cardYards: 150, tee: point(-150, 420),
                             greenCenter: point(0, 420), greenFront: nil, greenBack: nil,
                             line: [point(-150, 420), point(0, 420)],
                             hazards: [CourseHazard(kind: .bunker, outline: box(-25, 420, 6))])
        // Hole 3: 520 yards south, bending right.
        let three = CourseHole(number: 3, par: 5, cardYards: 515, tee: point(60, 430),
                               greenCenter: point(-64, 26), greenFront: nil, greenBack: nil,
                               line: [point(60, 430), point(60, 150), point(-64, 26)])
        return CourseRoundData(courseId: "demo", name: "Made-up Links", tee: tee, holes: [one, two, three])
    }()

    /// A spot on the first fairway, 150 yards up it.
    static let position = point(4, 150)
    static let wind = CourseWind(speedMph: 12, gustMph: 20, fromDegrees: 315, asOf: "10:30")

    /// For the tests: a spot given as yards east and north on the made-up course.
    static func spot(east: Double, north: Double) -> GeoPoint { point(east, north) }
}
