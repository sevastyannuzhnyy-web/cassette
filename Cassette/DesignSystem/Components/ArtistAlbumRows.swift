// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Rows of an artist's horizontal album shelf: a handful of albums reads as one line.
nonisolated enum ArtistAlbumRows {
    static func count(for albums: Int) -> Int { albums <= 4 ? 1 : 2 }

    static func items(for albums: Int, height: CGFloat, spacing: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.fixed(height), spacing: spacing), count: count(for: albums))
    }
}
