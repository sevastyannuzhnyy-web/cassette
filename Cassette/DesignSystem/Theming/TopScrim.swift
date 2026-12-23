// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

extension View {
    /// iPhone: a shade under the clock and the nav buttons, fixed while the page scrolls, so they read over
    /// any cover. Put it OUTSIDE `.ignoresSafeArea` of the scroll container: it measures the bar's inset.
    @ViewBuilder
    func cassetteTopScrim(_ isShown: Bool) -> some View {
        #if os(iOS)
        overlay(alignment: .top) {
            if isShown {
                GeometryReader { proxy in
                    // The pulled-down search field hangs below the buttons and needs the shade too.
                    let hasField = proxy.safeAreaInsets.top > 140
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.62), location: 0),
                            .init(color: .black.opacity(hasField ? 0.55 : 0.38), location: hasField ? 0.85 : 0.46),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: proxy.safeAreaInsets.top + CassetteSpacing.m)
                    .ignoresSafeArea(.container, edges: .top)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        #else
        self
        #endif
    }
}
