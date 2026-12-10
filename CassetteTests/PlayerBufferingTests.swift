// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import AudioStreaming
import Foundation
import Testing
@testable import Cassette

// Waiting for sound reaches the UI. On a slow network the song was silent while the mini player and
// the wave showed "pause", as if it played: the engine's .bufferring was only logged. Now
// PlayerState.isBuffering shows the wait once it outlasts a short grace period, the lock screen gets
// rate 0 meanwhile, and playbackState stays .playing for pause, likes and CarPlay.

@MainActor
private final class NowPlayingSpy: NowPlayingServiceProtocol {
    private(set) var snapshots: [NowPlayingSnapshot] = []

    func start() async {}
    func stop() async {}
    func setFavoritesService(_ service: any FavoritesServiceProtocol) async {}
    func update(with snapshot: NowPlayingSnapshot) async { snapshots.append(snapshot) }
    func pushPosition(elapsed: TimeInterval, rate: Float, duration: TimeInterval) async {}
    func pushPlaybackRate(_ rate: Float) async {}
}

private func makeSong(id: String = "s1") -> DisplayableSong {
    DisplayableSong(
        id: id, title: "Motion Picture Soundtrack", artist: "Radiohead",
        albumId: "alb1", albumName: "Kid A", artistId: "art1",
        genre: nil, duration: 300, trackNumber: 10, isDownloaded: false,
        coverArtId: nil, audioFormat: nil,
        replayGainTrackGain: nil, replayGainTrackPeak: nil,
        replayGainAlbumGain: nil, replayGainAlbumPeak: nil,
        replayGainBaseGain: nil, replayGainFallbackGain: nil
    )
}

/// A PlayerService with its own state and grace period, on the parts of an in-memory container.
/// The container is returned so it outlives the test body. The track is already playing.
private func makePlayer(delay: Duration) async throws -> (AppContainer, PlayerService, PlayerState, NowPlayingSpy) {
    let container = try AppContainer(inMemory: true)
    let state = PlayerState()
    let player = PlayerService(
        state: state, mediaResolver: container.mediaResolver, serverService: container.serverService,
        sessionService: container.sessionService, artworkImageCache: container.artworkImageCache,
        libraryService: container.libraryService, audioStreamCache: container.audioStreamCache,
        downloadService: container.downloadService, cacheSettings: container.cacheSettings,
        replayGainSettings: container.replayGainSettings, crossfadeSettings: container.crossfadeSettings,
        toastService: container.toastService, statsService: container.statsService,
        listenBrainzService: container.listenBrainzService, bufferingIndicatorDelay: delay
    )
    let spy = NowPlayingSpy()
    await player.setNowPlayingService(spy)
    state.currentTrack = makeSong()
    state.duration = 300
    state.position = 42
    state.playbackState = .playing
    return (container, player, state, spy)
}

// Serialized: every PlayerService here drives the one shared AVAudioSession.
@Suite("Waiting for sound", .serialized)
struct PlayerBufferingTests {

    @Test("engine buffering shows the wait after the delay, playbackState stays playing, lock screen rate 0")
    func bufferingShowsAfterDelay() async throws {
        let (_, player, state, spy) = try await makePlayer(delay: .zero)

        await player.handleAudioStateChanged(.bufferring)
        await player.bufferingTask?.value

        #expect(state.isBuffering)
        #expect(state.playbackState == .playing)
        #expect(spy.snapshots.last?.playbackRate == 0)
    }

    @Test("engine playing ends the wait and the lock screen clock runs again")
    func playingEndsWait() async throws {
        let (_, player, state, spy) = try await makePlayer(delay: .zero)
        await player.handleAudioStateChanged(.bufferring)
        await player.bufferingTask?.value

        await player.handleAudioStateChanged(.playing)

        #expect(!state.isBuffering)
        #expect(state.playbackState == .playing)
        #expect(spy.snapshots.last?.playbackRate == 1)
    }

    @Test("a late .bufferring that the engine already left for .playing does not open the wait")
    func staleBufferingIsIgnored() async throws {
        let (_, player, state, _) = try await makePlayer(delay: .zero)

        // The engine went bufferring (1) → playing (2), but the tasks carrying them arrived reversed.
        await player.handleAudioStateChanged(.playing, change: 2)
        await player.handleAudioStateChanged(.bufferring, change: 1)
        await player.bufferingTask?.value

        #expect(!state.isBuffering)
        #expect(state.playbackState == .playing)
    }

    @Test("a wait shorter than the delay never shows and pushes nothing")
    func shortWaitStaysHidden() async throws {
        let (_, player, state, spy) = try await makePlayer(delay: .seconds(3600))

        await player.handleAudioStateChanged(.bufferring)
        #expect(!state.isBuffering)
        await player.handleAudioStateChanged(.playing)
        // Cancelled by the close: the long sleep ends at once, and the wait must not appear after it.
        await player.bufferingTask?.value

        #expect(!state.isBuffering)
        #expect(state.playbackState == .playing)
        #expect(spy.snapshots.isEmpty)
    }

    @Test("pause while waiting ends the wait")
    func pauseEndsWait() async throws {
        let (_, player, state, _) = try await makePlayer(delay: .zero)
        await player.handleAudioStateChanged(.bufferring)
        await player.bufferingTask?.value

        await player.pause()

        #expect(!state.isBuffering)
        #expect(state.playbackState == .paused)
    }

    @Test("engine stop ends the wait without touching playbackState")
    func stopEndsWait() async throws {
        let (_, player, state, _) = try await makePlayer(delay: .zero)
        await player.handleAudioStateChanged(.bufferring)
        await player.bufferingTask?.value

        await player.handleAudioStateChanged(.stopped)

        #expect(!state.isBuffering)
        #expect(state.playbackState == .playing)
    }
}

// A failed start or a broken stream used to leave the player claiming it played: «Дальше» offline moved
// the title on while the old song went on, and «Играть» after a stream error showed pause over silence.
@Suite("Failed playback", .serialized)
struct PlayerFailureTests {

    private func twoSongs() -> [DisplayableSong] {
        [makeSong(), makeSong(id: "s2")]
    }

    @Test("a skip that cannot start keeps the current song and its state")
    func failedSkipRollsBack() async throws {
        let (_, player, state, _) = try await makePlayer(delay: .zero)
        state.queue = twoSongs()
        state.currentIndex = 0

        await #expect(throws: CassetteError.self) { try await player.skipToNext() }

        #expect(state.currentIndex == 0)
        #expect(state.playbackState == .playing)
    }

    @Test("play after a stream error starts the song again instead of claiming it plays")
    func resumeAfterErrorRestarts() async throws {
        let (_, player, state, _) = try await makePlayer(delay: .zero)
        state.queue = twoSongs()
        state.currentIndex = 1
        state.playbackState = .error(.timeout)

        await player.resume()

        // No server here, so the restart fails; before, resume() set .playing over a dead engine.
        #expect(state.playbackState == .error(.serverNotConfigured))
        #expect(state.currentIndex == 1)
    }
}
