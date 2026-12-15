import Foundation

/// The clubs a swing can be filed under. The watch offers the same list (SwingLabWatch/
/// WatchClubs.swift, which can't share this file), and the tests fail if the two differ.
enum Clubs {
    static let all = ["Driver", "3 Wood", "5 Wood", "Hybrid", "4 Iron", "5 Iron", "6 Iron",
                      "7 Iron", "8 Iron", "9 Iron", "PW", "GW", "SW", "LW"]

    /// How a club is said aloud when it is changed from the wrist: the wedges by name, not as letters.
    static func spoken(_ club: String) -> String {
        switch club {
        case "PW": return "Pitching wedge"
        case "GW": return "Gap wedge"
        case "SW": return "Sand wedge"
        case "LW": return "Lob wedge"
        default: return club
        }
    }
}
