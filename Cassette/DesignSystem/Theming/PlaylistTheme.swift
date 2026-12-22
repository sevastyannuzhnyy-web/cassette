// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Cross-platform colour palette for the themed detail surfaces (Apple-Music direction) — reused across the
/// playlist / album / artist heroes and BOTH platforms (deliberately no `#if os`). It takes the cover's colour,
/// deepens it so white text always reads, and produces the foreground palette; `PlaylistThemedBackground`
/// consumes the same theme for the blended background.
struct PlaylistTheme: Equatable, Sendable {
    /// The cover's colour, deepened (`Color.deepened`). `.clear` = not resolved yet → system-adaptive
    /// fallback (no blend).
    let dominantColor: Color

    init(dominantColor: Color) {
        self.dominantColor = dominantColor == .clear ? .clear : dominantColor.deepened()
    }

    var isThemed: Bool { dominantColor != .clear }
    /// The page is always dark once themed; nil = follow the device.
    var colorScheme: ColorScheme? { isThemed ? .dark : nil }

    var contentColor: Color { isThemed ? .white : .primary }
    var secondaryContentColor: Color { isThemed ? .white.opacity(0.72) : .secondary }
    /// Metadata line (year, genre, format, date).
    var tertiaryContentColor: Color { isThemed ? .white.opacity(0.62) : .secondary.opacity(0.8) }
}
