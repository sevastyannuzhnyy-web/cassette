// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
@testable import Cassette

/// Плитка «Исполнители» на Главной не остаётся пустым кругом, когда у самого слушаемого нет фото.
@MainActor
struct HomeArtistCoverTests {
    @Test func `skips artists without a photo`() async {
        var asked: [String] = []
        let cover = await HomeViewModel.artistCover(among: ["a", "a", "b", "c"]) { id in
            asked.append(id)
            return id == "b" ? "cover-b" : nil
        }
        #expect(cover == "cover-b")
        #expect(asked == ["a", "b"])
    }

    @Test func `falls back to the first artist, whose silhouette is drawn`() async {
        #expect(await HomeViewModel.artistCover(among: ["a", "b"]) { _ in nil } == "a")
        #expect(await HomeViewModel.artistCover(among: []) { _ in "x" } == nil)
    }
}
