// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import OSLog

/// What a tap on a song or a Play button calls: a start that fails says why, a silent tap reads as a dead button.
/// Callers that word their own error (the wave, the mini player) call `playerService` directly.
extension AppContainer {
    @discardableResult
    func play(_ songs: [DisplayableSong], at index: Int = 0) async -> Bool {
        await orTell { try await playerService.play(tracks: songs, startIndex: index) }
    }

    @discardableResult
    func playShuffled(_ songs: [DisplayableSong]) async -> Bool {
        await orTell { try await playerService.playShuffled(tracks: songs) }
    }

    #if !MOOZIG_STORE
    /// Where a song the server has just downloaded goes (GET-01).
    enum FetchedSongPlace: Equatable { case next, now, alone, libraryOnly }

    /// Something is on: it plays to its end and the new song follows. On a pause it starts right away, the queue
    /// stays behind it. A station has no queue to join.
    static func placeForFetched(in state: PlayerState) -> FetchedSongPlace {
        if state.isLiveStream { return .libraryOnly }
        // A queue on its way has a place too, even when nothing has played before it.
        if state.playbackState == .loading { return .next }
        guard state.queue.indices.contains(state.currentIndex) else { return .alone }
        return state.playbackState == .playing ? .next : .now
    }

    func playFetched(_ song: DisplayableSong) async {
        let title: String
        switch Self.placeForFetched(in: playerState) {
        case .alone:
            await play([song])
            return
        case .now:
            await playerService.insertNext([song])
            _ = await orTell { try await playerService.skipToNext() }
            return
        case .next:
            await playerService.insertNext([song])
            title = "Сыграет следующей"
        case .libraryOnly:
            title = "Песня в библиотеке"
        }
        toastService.showConfirmation(title, subtitle: [song.title, song.artist].compactMap(\.self).joined(separator: " · "), coverArtId: song.coverArtId)
    }
    #endif

    private func orTell(_ start: () async throws -> Void) async -> Bool {
        do {
            try await start()
            return true
        } catch {
            Logger.player.error("[PLAYBACK] play failed: \(error.logText, privacy: .public)")
            toastService.showError(UserFacingError.playbackMessage(error))
            return false
        }
    }
}
