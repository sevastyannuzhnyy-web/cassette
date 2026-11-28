// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

extension TimeInterval {
    /// Returns (number, unit) for Wrapped stat hero display.
    func wrappedHeroFormat() -> (number: String, unit: String) {
        let totalMinutes = Int(self / 60)
        if totalMinutes < 60 {
            return ("\(totalMinutes)", totalMinutes.ruForm("минута музыки", "минуты музыки", "минут музыки"))
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if minutes > 0 {
            return ("\(hours) ч \(minutes) мин", String(localized: "listened"))
        }
        return ("\(hours)", hours.ruForm("час музыки", "часа музыки", "часов музыки"))
    }

    /// Returns (number, unit) for Wrapped stat hero display — always in minutes.
    /// Uses a non-breaking space (U+00A0) as thousands separator to avoid locale bugs.
    func wrappedHeroMinutesFormat() -> (number: String, unit: String) {
        let totalMinutes = max(0, Int(self / 60))
        let formatter = NumberFormatter()
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = "\u{00A0}"
        formatter.groupingSize = 3
        let number = formatter.string(from: totalMinutes as NSNumber) ?? "\(totalMinutes)"
        let unit = totalMinutes.ruForm("минута музыки", "минуты музыки", "минут музыки")
        return (number, unit)
    }

    /// Short compact label for secondary display («42 мин», «2 ч 15 мин», «3 ч»).
    func wrappedCompactLabel() -> String {
        let totalMinutes = Int(self / 60)
        if totalMinutes < 60 { return "\(totalMinutes) мин" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return minutes > 0 ? "\(hours) ч \(minutes) мин" : "\(hours) ч"
    }
}
