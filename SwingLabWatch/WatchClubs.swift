import Foundation

/// The clubs offered on the watch. Must match the phone's list (SwingLab/Models/Clubs.swift): the
/// phone ignores a club it doesn't know, and the tests fail if the two differ.
enum WatchClubs {
    static let all = ["Driver", "3 Wood", "5 Wood", "Hybrid", "4 Iron", "5 Iron", "6 Iron",
                      "7 Iron", "8 Iron", "9 Iron", "PW", "GW", "SW", "LW"]
}
