// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
import Foundation
@testable import Cassette

@MainActor
@Suite("CarPlay lists")
struct CarPlayFeedTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test("asks again after a while, not twice at once and not on every tab flip")
    func freshness() {
        var feed = CarPlayFeed()
        let first = feed.begin(now: start)
        let whileLoading = feed.begin(now: start)
        _ = feed.loaded(["a"], now: start)
        let tooSoon = feed.begin(now: start + CarPlayFeed.freshness - 1)
        let later = feed.begin(now: start + CarPlayFeed.freshness)
        #expect([first, whileLoading, tooSoon, later] == [true, false, false, true])
    }

    @Test("redraws only when the list changed")
    func redraw() {
        var feed = CarPlayFeed()
        let first = feed.loaded(["a"], now: start)
        let same = feed.loaded(["a"], now: start)
        let changed = feed.loaded(["b", "a"], now: start)
        #expect([first, same, changed] == [true, false, true])
    }

    @Test("an error never replaces a list already shown, and can be retried at once")
    func failure() {
        var feed = CarPlayFeed()
        _ = feed.begin(now: start)
        let firstFailure = feed.failed()
        let retry = feed.begin(now: start)
        _ = feed.loaded(["a"], now: start)
        let laterFailure = feed.failed()
        #expect([firstFailure, retry, laterFailure] == [true, true, false])
    }

    #if os(iOS)
    @Test("shuffle and repeat are hidden in the wave, as on the phone")
    func waveButtons() {
        let nowPlaying = CarPlayNowPlaying(library: nil)
        #expect(nowPlaying.buttons(isWave: true).isEmpty)
        #expect(nowPlaying.buttons(isWave: false).count == 2)
    }
    #endif
}
