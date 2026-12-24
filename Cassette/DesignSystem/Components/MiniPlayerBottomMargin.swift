// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

#if os(iOS)
/// Reserves bottom scroll-content space so the mini player never overlaps the last, tappable rows.
///
/// The space needed differs by OS, because the mini player is hosted differently:
/// - **iOS 26**: the system `tabViewBottomAccessory` already extends the scroll safe area, so most
///   scroll views need nothing. Only edge-to-edge detail views whose content bleeds under it
///   (`bleedsToBottom`) reserve extra breathing room.
/// - **iOS 18**: the mini player is hosted via `safeAreaInset` on the `TabView`, which does NOT
///   extend the *scroll* safe area — so EVERY scrollable screen must reserve the space itself.
///
/// Mirrors `MainTabView.hasTrack` so the margin only exists while the bar is shown.
private struct MiniPlayerBottomMargin: ViewModifier {
    @Environment(\.appContainer) private var container
    let bleedsToBottom: Bool
    let header: DetailHeaderScroll?

    private var isMiniPlayerVisible: Bool {
        container?.playerState.currentTrack != nil || container?.playerState.isLiveStream == true
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !bleedsToBottom {
            // The system accessory already reserves scroll safe area; a margin would over-space.
            content
        } else {
            // iOS 18: the safeAreaInset host reserves no scroll space, so reserve it here for every view.
            content.bottomScrollMargin(isMiniPlayerVisible ? CassetteSpacing.miniPlayerBottomMargin : 0, header: header)
        }
    }
}

extension View {
    /// A collapsing header counts where the list ends, so it is told the margin and gets it as safe area:
    /// `contentMargins` is content height in a List but an inset in a ScrollView.
    func bottomScrollMargin(_ margin: CGFloat, header: DetailHeaderScroll?) -> some View {
        contentMargins(.bottom, header == nil ? margin : 0, for: .scrollContent)
            .safeAreaPadding(.bottom, header == nil ? 0 : margin)
            .onChange(of: margin, initial: true) { header?.bottomMargin = margin }
    }
}
#endif

extension View {
    /// Reserves bottom scroll space so the mini player never covers the last rows (iOS only; no-op on macOS).
    ///
    /// - Parameter bleedsToBottom: pass `true` for edge-to-edge detail views whose content scrolls under
    ///   the mini player on iOS 26 too (e.g. album / playlist detail). Plain lists leave it `false` — they
    ///   only need the margin on iOS 18.
    /// - Parameter header: the collapsing header of the same screen, if it has one.
    @ViewBuilder
    func miniPlayerBottomMargin(bleedsToBottom: Bool = false, header: DetailHeaderScroll? = nil) -> some View {
        #if os(iOS)
        modifier(MiniPlayerBottomMargin(bleedsToBottom: bleedsToBottom, header: header))
        #else
        self
        #endif
    }
}
