// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
@testable import Cassette

@Suite("Имя плейлиста для показа")
struct PlaylistDisplayNameTests {
    @Test func moodPlaylistShownInRussian() {
        #expect(PlaylistDisplayName.of(Mood.night.playlistName) == "Moozig · Ночь")
        #expect(PlaylistDisplayName.of(Mood.workout.playlistName) == "Moozig · Тренировка")
    }

    @Test func wrappedPlaylistShownInRussian() {
        #expect(PlaylistDisplayName.of("Moozig Wrapped 2026") == "Итоги Moozig 2026")
    }

    @Test func preMoozigNamesShownUnderTheNewName() {
        #expect(PlaylistDisplayName.of(Mood.night.legacyPlaylistName) == "Moozig · Ночь")
        #expect(PlaylistDisplayName.of("Cassette Wrapped 2025") == "Итоги Moozig 2025")
    }

    @Test func userPlaylistsUntouched() {
        #expect(PlaylistDisplayName.of("Cassette Wrapped Favourites") == "Cassette Wrapped Favourites")
        #expect(PlaylistDisplayName.of("Cassette · Rainy") == "Cassette · Rainy")
        #expect(PlaylistDisplayName.of("Road trip") == "Road trip")
    }
}
