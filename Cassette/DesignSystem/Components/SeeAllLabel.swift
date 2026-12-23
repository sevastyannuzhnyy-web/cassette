// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// «Все» справа от заголовка раздела. Зона нажатия 44×44, а строка заголовка остаётся прежней высоты:
/// лишняя высота убирается отрицательным отступом.
struct SeeAllLabel: View {
    var body: some View {
        Text("See all")
            .font(.cassetteCaption)
            .foregroundStyle(Color.cassetteAccent)
            .frame(
                minWidth: CassetteHitTarget.minimum,
                minHeight: CassetteHitTarget.minimum,
                alignment: .trailing
            )
            .contentShape(Rectangle())
            .padding(.vertical, -CassetteSpacing.m)
    }
}
