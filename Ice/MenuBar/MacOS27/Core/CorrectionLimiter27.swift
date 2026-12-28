//
//  CorrectionLimiter27.swift
//  Ice
//

import Foundation

/// Bounds how often Ice puts back a switch something else changed.
///
/// Ice corrects MenuBarAgent's list whenever it stops matching (see `Concealer27.checkSwitches()`).
/// Should anything keep changing it back, the two would rewrite the list, and lay the bar out,
/// without end. So only so many corrections are made in any stretch of time, and the next one
/// waits until the oldest has aged out.
struct CorrectionLimiter27 {
    /// The most corrections in any stretch of ``interval`` seconds.
    let limit: Int

    /// The length of the stretch, in seconds.
    let interval: Double

    private var corrections = [Double]()

    init(limit: Int, interval: Double) {
        self.limit = limit
        self.interval = interval
    }

    /// Takes a correction if one is left, or returns when to ask again.
    ///
    /// - Returns: `nil` if the correction may be made now.
    mutating func take(at now: Double) -> Double? {
        // The same sum as is returned below, so that asking again at that very time succeeds.
        corrections.removeAll { now >= $0 + interval }
        if corrections.count >= limit, let oldest = corrections.first {
            return oldest + interval
        }
        corrections.append(now)
        return nil
    }
}
