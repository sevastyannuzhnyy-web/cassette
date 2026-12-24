// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

nonisolated enum WrappedYearPalette {
    /// Киноварь Moozig, как у карточки «Поделиться»: фон «Итогов» любого года.
    static let colors = [
        Color(red: 0.839, green: 0.227, blue: 0.047), // #D63A0C
        Color(red: 0.478, green: 0.106, blue: 0.016), // #7A1B04
        Color(red: 0.886, green: 0.314, blue: 0.118), // #E2501E
    ]

    // MARK: - Medal colors

    static let medalGold   = Color(red: 1.0,  green: 0.84, blue: 0.0)
    static let medalSilver = Color(red: 0.75, green: 0.75, blue: 0.75)
    static let medalBronze = Color(red: 0.80, green: 0.50, blue: 0.20)
}
