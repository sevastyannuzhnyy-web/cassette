// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftSonic

/// How the wave answered a queue that has ended.
nonisolated enum WaveAfterQueue: Sendable, Equatable {
    case started
    /// No wave to go on with: the player stops at the end of the queue.
    case unavailable
    /// The queue changed while the wave was asked: the wave stays out of it.
    case overtaken
}

protocol PlayerServiceProtocol: AnyObject, Sendable {
    /// Observable playback state (MainActor-isolated).
    /// Consumed by MiniPlayer, FullPlayer, NowPlayingService, and (v1.2) CarPlay scene.
    /// Never duplicate this state in a view model.
    var state: PlayerState { get }

    func play(tracks: [DisplayableSong], startIndex: Int) async throws
    /// Plays the given tracks in shuffled order and marks the session shuffled in one step, so the
    /// queue's shuffle toggle reflects ON immediately. Preserves the original (unshuffled) order so
    /// the toggle can restore it. Replaces the current queue. Empty input is a no-op.
    func playShuffled(tracks: [DisplayableSong]) async throws
    func resume() async
    func pause() async
    func stop() async
    func skipToNext() async throws
    func skipToPrevious() async throws
    /// The previous track even past 3 s (a swipe shows the previous cover); track 0 restarts.
    func skipToPreviousTrack() async throws
    func seek(to position: TimeInterval) async
    func setRepeatMode(_ mode: RepeatMode) async
    func toggleShuffle() async
    func appendToQueue(_ tracks: [DisplayableSong]) async
    func playNext(_ song: DisplayableSong) async
    func playNext(_ songs: [DisplayableSong]) async
    /// Play Next without its toast, for a caller that words its own.
    func insertNext(_ songs: [DisplayableSong]) async
    func addToQueue(_ song: DisplayableSong) async
    func addToQueue(_ songs: [DisplayableSong]) async
    func removeFromQueue(at index: Int) async
    func moveInQueue(fromIndex: Int, toIndex: Int) async
    func restoreSession() async
    /// On launch or eligible focus, restores the queue saved by another Cassette installation.
    func restoreFromOtherDevice() async -> Bool
    func handleNetworkRestored() async
    /// Starts live stream playback of an Internet Radio Station.
    /// Clears the current queue's playing state but preserves the queue itself.
    func playRadio(_ station: InternetRadioStation) async throws
    /// Builds a Smart Shuffle queue via LibraryService and starts playback. Replaces the current queue.
    /// Throws `CassetteError.smartShuffleEmpty` if no eligible tracks (library too small / no downloads offline).
    func playSmartShuffle() async throws
    /// Enters Smart Shuffle, or leaves it and restores the queue it replaced.
    func toggleSmartShuffle() async throws
    /// Builds an Instant Mix from a seed (song/album/artist) via LibraryService similarity and starts playback.
    /// Replaces the current queue.
    ///
    /// Pass `seedTrack` whenever the caller already holds the seed song: it starts playing at once and the
    /// mix is grafted behind it, so the similarity queries — tens of seconds against an AudioMuse server —
    /// happen over music instead of silence. Without it the call blocks until the whole mix is built and
    /// throws `CassetteError.instantMixEmpty` when the server returns nothing.
    func playInstantMix(from seed: InstantMixSeed, startingWith seedTrack: DisplayableSong?) async throws
    /// The same mix behind a song that is already the current one: playback, pause and queue stay as they are.
    func appendInstantMix(from seed: InstantMixSeed, behind seedTrack: DisplayableSong) async
    /// The switch "then the wave": what happens after the last song of a queue. Persisted.
    func setContinuesWithWave(_ enabled: Bool) async
    /// Told by the wave when it takes the queue over and when it leaves it.
    func setWavePlaying(_ playing: Bool) async
    /// Applies the given volume (0.0–1.0) to AVPlayer and persists it to UserDefaults.
    func setVolume(_ volume: Float) async
    func togglePlayPause() async
    /// Pauses at the date, fading out, or at the end of the song; nil turns the timer off.
    func setSleepTimer(_ timer: SleepTimer?) async
    /// Lightweight position-only flush — called from scenePhase .inactive on iOS.
    func saveCurrentPosition() async
    /// Re-reads ReplayGainSettings and reapplies gain to the current track.
    /// Call this whenever the user changes any ReplayGain setting.
    func replayGainSettingsDidChange() async
    /// Updates the stored CrossfadeConfig snapshot from CrossfadeSettings.
    /// Call whenever the user changes any crossfade setting.
    func crossfadeSettingsDidChange() async
    /// Stops the audio engine synchronously without going through the actor.
    /// Only safe to call during app termination (single-threaded, no concurrent access).
    nonisolated func stopAudioEngineSync()
}

extension PlayerServiceProtocol {
    func restoreFromOtherDevice() async -> Bool { false }
    func setWavePlaying(_ playing: Bool) async {}
    func setSleepTimer(_ timer: SleepTimer?) async {}
}
