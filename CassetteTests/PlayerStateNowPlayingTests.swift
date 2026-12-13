// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Observation
import SwiftSonic
import Testing
@testable import Cassette

// The tab bar's mini player host only needs to know that something is loaded. When it read
// currentTrack, every song change rebuilt the accessory and its track transition never ran.

@MainActor
@Suite("PlayerState.hasNowPlaying")
struct PlayerStateNowPlayingTests {
    private func song(_ id: String) -> DisplayableSong {
        DisplayableSong(
            id: id, title: id, artist: nil, albumId: nil, albumName: nil, artistId: nil,
            genre: nil, duration: 180, trackNumber: nil, isDownloaded: false,
            coverArtId: nil, audioFormat: nil,
            replayGainTrackGain: nil, replayGainTrackPeak: nil,
            replayGainAlbumGain: nil, replayGainAlbumPeak: nil,
            replayGainBaseGain: nil, replayGainFallbackGain: nil
        )
    }

    /// True if reading `hasNowPlaying` gets notified by `change`.
    private func notifies(_ state: PlayerState, _ change: () -> Void) -> Bool {
        var fired = false
        withObservationTracking { _ = state.hasNowPlaying } onChange: { fired = true }
        change()
        return fired
    }

    @Test("follows a song or radio being loaded")
    func presence() throws {
        let state = PlayerState()
        #expect(!state.hasNowPlaying)
        state.currentTrack = song("a")
        #expect(state.hasNowPlaying)
        state.currentTrack = nil
        #expect(!state.hasNowPlaying)
        state.currentRadio = try JSONDecoder().decode(
            InternetRadioStation.self, from: Data(#"{"id": "r", "name": "R", "streamUrl": "https://example.com/r"}"#.utf8))
        #expect(state.hasNowPlaying)
    }

    @Test("a song change does not notify a reader of presence")
    func songChangeIsSilent() {
        let state = PlayerState()
        state.currentTrack = song("a")
        #expect(!notifies(state) { state.currentTrack = song("b") })
        #expect(notifies(state) { state.currentTrack = nil })
    }
}
