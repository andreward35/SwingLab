import Foundation
#if canImport(CryptoKit)
import CryptoKit          // every iPhone has it; the Linux machines that run the checks do not
#endif

/// The rules for free use and invites. Pure logic, tested on its own.
///
/// Everyone gets a few analysed swings each calendar month. Beyond that you need an invite.
/// An invite is a code made by the app's owner for ONE phone: the phone shows a short device
/// code, the owner signs it with a private key only they hold, and the app checks that
/// signature with the matching public key below. No server is involved, a code can't be
/// forged without the private key, and it doesn't work on any other phone.
enum AccessRules {
    static let freeAnalysesPerMonth = 3

    /// The owner's public key (32 bytes, base64). Invite codes are signatures made with the matching
    /// private key, which is kept outside the app (as the INVITE_PRIVATE_KEY secret on GitHub).
    static let invitePublicKey = "d7xIIxhAY142HEEB2UVnkqowbcIKpUPbV45fIGP1Gm8="

    /// Months are always counted on the ordinary Western calendar, in the phone's time zone. A
    /// phone set to another calendar (Buddhist, Japanese) would otherwise write years that sort
    /// far ahead of the real one, and the free allowance would stop renewing if the setting changed.
    static var months: Calendar { Calendar(identifier: .gregorian) }

    static func monthKey(_ date: Date, calendar: Calendar = AccessRules.months) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    /// When the free allowance next resets: the first moment of next month.
    static func nextReset(after date: Date, calendar: Calendar = AccessRules.months) -> Date {
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        return calendar.date(byAdding: .month, value: 1, to: start) ?? date
    }

    /// The first day of the month after a "2026-12" style key.
    static func resetDate(afterMonth key: String, calendar: Calendar = AccessRules.months) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)) else { return nil }
        return calendar.date(byAdding: .month, value: 1, to: start)
    }

    // MARK: Guarding against a changed clock
    //
    // The phone's own clock can be set to anything, so it is never allowed to start a new month.
    // The allowance belongs to the "confirmed month", and that only moves forward when the app
    // has seen the real date from the internet.

    /// First run: start from the phone's month, provisionally, until an online check confirms it.
    static func begin(_ clock: inout ClockGuard, now: Date, calendar: Calendar = AccessRules.months) {
        if clock.confirmedMonth.isEmpty { clock.confirmedMonth = monthKey(now, calendar: calendar) }
    }

    /// True when the phone says a new month has started but the app hasn't confirmed it online yet.
    static func awaitingOnlineCheck(_ clock: ClockGuard, now: Date, calendar: Calendar = AccessRules.months) -> Bool {
        monthKey(now, calendar: calendar) > clock.confirmedMonth
    }

    /// Apply the real date from the internet.
    static func confirm(_ clock: inout ClockGuard, usage: inout UsageRecord, networkNow: Date,
                        calendar: Calendar = AccessRules.months) {
        let real = monthKey(networkNow, calendar: calendar)
        if real > clock.confirmedMonth {
            clock.confirmedMonth = real             // a genuine new month: the count starts again
        } else if real < clock.confirmedMonth, !clock.confirmedOnline {
            // The app was first opened with the clock set ahead. Move back to the real month
            // and bring the count along, so the false start earns nothing.
            if usage.month == clock.confirmedMonth { usage.month = real }
            clock.confirmedMonth = real
        }
        clock.confirmedOnline = true
    }

    private static let alphabet = Array("ABCDEFGHJKMNPQRSTVWXYZ23456789")   // no look-alikes

    static func makeDeviceCode() -> String {
        var generator = SystemRandomNumberGenerator()
        return String((0..<8).map { _ in alphabet[Int(generator.next() % UInt64(alphabet.count))] })
    }

    /// Upper case, letters and digits only, so "abcd-efgh" and "ABCD EFGH" are the same code.
    static func normalise(deviceCode: String) -> String {
        String(deviceCode.uppercased().filter { $0.isLetter || $0.isNumber })
    }

    static func display(_ deviceCode: String) -> String {
        let clean = normalise(deviceCode: deviceCode)
        guard clean.count == 8 else { return clean }
        return clean.prefix(4) + "-" + clean.suffix(4)
    }

    /// Exactly what the owner signs for a given phone.
    static func message(for deviceCode: String) -> Data {
        Data(("swinglab-invite-v1:" + normalise(deviceCode: deviceCode)).utf8)
    }

    #if canImport(CryptoKit)
    private static func decodeBase64URL(_ text: String) -> Data? {
        var s = text.filter { !$0.isWhitespace }
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s.append("=") }
        return Data(base64Encoded: s)
    }

    static func isValid(invite: String, deviceCode: String, publicKeyBase64: String = invitePublicKey) -> Bool {
        guard let keyData = Data(base64Encoded: publicKeyBase64), keyData.count == 32,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let signature = decodeBase64URL(invite), signature.count == 64 else { return false }
        return key.isValidSignature(signature, for: message(for: deviceCode))
    }
    #endif
}

/// Which month the free allowance currently belongs to, and whether that has been checked online.
struct ClockGuard: Codable, Equatable {
    var confirmedMonth = ""
    var confirmedOnline = false
}

/// How many analyses have been used in which month.
struct UsageRecord: Codable, Equatable {
    var month = ""
    var count = 0

    func used(in month: String) -> Int { self.month == month ? count : 0 }

    mutating func add(in month: String) {
        if self.month != month {
            self.month = month
            count = 0
        }
        count += 1
    }
}
