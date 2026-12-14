import UIKit

/// Keeps the screen from locking while something is running that a lock would break.
///
/// Saved clips can only be read while the iPhone is unlocked, so a phone that locks itself in
/// the middle of measuring, exporting or building the 3D view makes the job fail. Range mode and
/// each long job take a hold and give it back when they finish; the screen may lock again once
/// nobody holds it. Counting the holds means one job ending can't switch the screen lock back on
/// under another that is still running.
@MainActor
enum ScreenAwake {
    private static var holds = 0

    static func hold() {
        holds += 1
        UIApplication.shared.isIdleTimerDisabled = true
    }

    static func release() {
        holds = max(0, holds - 1)
        if holds == 0 { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
