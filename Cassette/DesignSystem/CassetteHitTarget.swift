// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Минимальная зона нажатия (HIG): 44×44 pt.
enum CassetteHitTarget {
    static let minimum: CGFloat = 44
}

extension View {
    /// Зона нажатия не меньше 44×44 pt при том же виде: рамка вокруг значка дорастает до минимума,
    /// и тап ловит вся рамка, а не только залитые пиксели значка. Ставится на метку кнопки,
    /// после её видимой рамки и фона.
    func cassetteHitTarget() -> some View {
        frame(minWidth: CassetteHitTarget.minimum, minHeight: CassetteHitTarget.minimum)
            .contentShape(Rectangle())
    }
}
