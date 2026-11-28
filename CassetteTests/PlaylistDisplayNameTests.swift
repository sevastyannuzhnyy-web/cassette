// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
@testable import Cassette

@Suite("Имя плейлиста для показа")
struct PlaylistDisplayNameTests {
    @Test func moodPlaylistShownInRussian() {
        #expect(PlaylistDisplayName.of(Mood.night.playlistName) == "Cassette · Ночь")
        #expect(PlaylistDisplayName.of(Mood.workout.playlistName) == "Cassette · Тренировка")
    }

    @Test func wrappedPlaylistShownInRussian() {
        #expect(PlaylistDisplayName.of("Cassette Wrapped 2026") == "Итоги Cassette 2026")
    }

    @Test func userPlaylistsUntouched() {
        #expect(PlaylistDisplayName.of("Cassette Wrapped Favourites") == "Cassette Wrapped Favourites")
        #expect(PlaylistDisplayName.of("Cassette · Rainy") == "Cassette · Rainy")
        #expect(PlaylistDisplayName.of("Road trip") == "Road trip")
    }
}
