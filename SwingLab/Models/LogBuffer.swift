import Foundation

/// A short running record of what the app did, so a problem on a real phone can be described.
/// It holds events and numbers only: never video, sound, body positions or anything the golfer typed.
struct LogBuffer {
    /// Older lines fall off the top once the record is this long.
    static let limit = 400
    /// One event never takes more room than this.
    static let lineLength = 300

    private(set) var lines: [String] = []

    init(text: String = "") {
        lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        trim()
    }

    mutating func add(_ event: String, at date: Date, timeZone: TimeZone = .current) {
        let oneLine = event.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        lines.append(Self.stamp(date, timeZone: timeZone) + "  " + String(oneLine.prefix(Self.lineLength)))
        trim()
    }

    mutating func clear() {
        lines = []
    }

    /// Oldest first, one event per line.
    var text: String { lines.joined(separator: "\n") }

    /// Newest first, for reading on the phone.
    var newestFirst: String { lines.reversed().joined(separator: "\n") }

    private mutating func trim() {
        if lines.count > Self.limit { lines.removeFirst(lines.count - Self.limit) }
    }

    /// "12-14 03:41:07": month, day and time on the phone's clock.
    static func stamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.month, .day, .hour, .minute, .second], from: date)
        return String(format: "%02d-%02d %02d:%02d:%02d", c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}
