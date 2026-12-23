// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// When a CarPlay tab asks the server again, and whether the answer replaces what the driver sees.
nonisolated struct CarPlayFeed {
    /// Tab and screen callbacks come in pairs, and flipping between tabs should not hammer the server.
    static let freshness: TimeInterval = 30

    private var isLoading = false
    private var loadedAt: Date?
    private var shownIds: [String]?

    /// `true` when a request should go out now; it must then end in `loaded` or `failed`.
    mutating func begin(now: Date) -> Bool {
        guard !isLoading, loadedAt.map({ now.timeIntervalSince($0) >= Self.freshness }) ?? true else { return false }
        isLoading = true
        return true
    }

    /// `true` when the list has to be redrawn: the same list again would only lose the driver's place.
    mutating func loaded(_ ids: [String], now: Date) -> Bool {
        isLoading = false
        loadedAt = now
        defer { shownIds = ids }
        return ids != shownIds
    }

    /// `true` when the failure has to be shown: a list already on screen beats «Недоступно».
    mutating func failed() -> Bool {
        isLoading = false
        return shownIds == nil
    }
}
