// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

/// Stable cross-process DTO for the current now-playing state.
/// Never rename fields — UserDefaults persists JSON between app and widget processes.
nonisolated struct SharedNowPlayingState: Codable, Hashable, Sendable {
    let track: SharedTrackInfo?
    let isPlaying: Bool
    let lastUpdated: Date
    /// Past it the song is over and a living app would have written again: it was killed. Nil for a radio
    /// and in JSON written before the field.
    var endsAt: Date?

    func isPlaying(at date: Date) -> Bool {
        isPlaying && (endsAt.map { date < $0 } ?? true)
    }

    /// The moment a widget has to redraw itself without the app.
    func stopDate(after now: Date) -> Date? {
        isPlaying(at: now) ? endsAt : nil
    }
}
