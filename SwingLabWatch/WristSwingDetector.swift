import Foundation

/// A swing as felt at the lead wrist.
struct WristSwing {
    var takeaway: Double        // seconds, on the same clock as the samples fed in
    var top: Double
    var impact: Double
    var peakRate: Double        // fastest wrist rotation, radians per second

    var backswing: Double { top - takeaway }
    var downswing: Double { impact - top }
    var tempo: Double { downswing > 0 ? backswing / downswing : 0 }
}

/// EXPERIMENTAL. Finds full swings in the watch's rotation-rate signal.
///
/// A golf swing has a distinctive shape at the wrist: still at address, a second or so of
/// moderate rotation going back, a brief lull at the top, then a burst several times faster
/// coming down. The detector waits for the burst, then looks back through the last few
/// seconds to find the lull (top) and the start of the motion (takeaway).
///
/// The thresholds are estimates checked only against simulated signals, not real wrists.
/// Impact is taken as the moment of fastest rotation, which is close to but not exactly
/// when the club meets the ball.
final class WristSwingDetector {
    private var times: [Double] = []
    private var rates: [Double] = []
    private var burstStart: Double?
    private var lastSwingEnd = -Double.infinity

    private let fast = 10.0             // rad/s: only a real downswing gets here
    private let quiet = 0.8             // rad/s: below this the wrist is "still"
    private let keep = 4.0              // seconds of history

    /// Feed one sample of rotation-rate magnitude. Returns a swing when one has just finished.
    func add(time: Double, rate: Double) -> WristSwing? {
        times.append(time)
        rates.append(rate)
        while let first = times.first, time - first > keep {
            times.removeFirst()
            rates.removeFirst()
        }

        if burstStart == nil {
            if rate > fast, time - lastSwingEnd > 1.0 { burstStart = time }
            return nil
        }
        guard let start = burstStart else { return nil }
        // The burst is over once the wrist has slowed, or after half a second regardless.
        guard rate < fast * 0.4 || time - start > 0.5 else { return nil }
        burstStart = nil
        lastSwingEnd = time
        return analyse(burstStart: start, end: time)
    }

    private func analyse(burstStart: Double, end: Double) -> WristSwing? {
        let n = times.count
        guard n > 20 else { return nil }

        // Impact: fastest rotation inside the burst.
        var impact = -1
        for k in 0..<n where times[k] >= burstStart && times[k] <= end {
            if impact < 0 || rates[k] > rates[impact] { impact = k }
        }
        guard impact > 0 else { return nil }

        // Top: the slowest moment in the half second or so before the burst.
        var top = -1
        for k in 0..<impact where times[k] >= times[impact] - 0.7 && times[k] <= times[impact] - 0.08 {
            if top < 0 || rates[k] < rates[top] { top = k }
        }
        guard top > 0, rates[top] < fast * 0.3 else { return nil }

        // Takeaway: walk back from the top through the backswing until the wrist was still.
        var k = top
        var sawBackswing = false
        while k > 0, times[top] - times[k] < 2.5 {
            if rates[k] > 1.5 { sawBackswing = true }
            if sawBackswing, rates[k] < quiet { break }
            k -= 1
        }
        guard sawBackswing, rates[k] < quiet else { return nil }

        let swing = WristSwing(takeaway: times[k], top: times[top], impact: times[impact], peakRate: rates[impact])
        // Reject anything that isn't shaped like a golf swing.
        guard swing.backswing > 0.35, swing.backswing < 2.2, swing.downswing > 0.12, swing.downswing < 0.6 else { return nil }
        return swing
    }
}
