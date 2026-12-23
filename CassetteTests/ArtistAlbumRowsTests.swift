// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
import CoreGraphics
@testable import Cassette

@Suite("Artist album shelf")
struct ArtistAlbumRowsTests {
    @Test("up to four albums stay in one row", arguments: [(1, 1), (4, 1), (5, 2), (30, 2)])
    func rows(albums: Int, expected: Int) {
        #expect(ArtistAlbumRows.items(for: albums, height: 196, spacing: 12).count == expected)
    }
}
