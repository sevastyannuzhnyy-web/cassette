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
