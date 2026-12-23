// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

// MARK: - Spacing scale (4pt grid)

enum CassetteSpacing {
    static let xs: CGFloat    = 4
    static let s: CGFloat     = 8
    static let m: CGFloat     = 12
    static let l: CGFloat     = 16   // default horizontal screen padding
    static let xl: CGFloat    = 20
    static let xxl: CGFloat   = 24   // between sections
    static let xxxl: CGFloat  = 32
    static let xxxxl: CGFloat = 48

    /// Bottom scroll margin reserved for the iOS tabViewBottomAccessory mini player,
    /// which floats over tab content without extending the safe area.
    static let miniPlayerBottomMargin: CGFloat = 80

    /// Standard UITabBar height (iPhone portrait). On iOS 18 the mini player is hosted
    /// via `safeAreaInset` on the TabView, which places content over the tab bar rather
    /// than above it — this lifts it clear. The home-indicator inset is handled separately.
    static let legacyTabBarHeight: CGFloat = 49
}

// MARK: - Corner radius scale

enum CassetteCornerRadius {
    static let xs: CGFloat       = 4
    static let s: CGFloat        = 6
    static let standard: CGFloat = 8    // all cover arts, most cards
    static let large: CGFloat     = 12   // full-player cover art, sheets
    static let hero: CGFloat      = 20   // Wrapped stat hero, year card
    static let pill: CGFloat      = 999  // capsule buttons
}

// MARK: - Adaptive music layouts

/// Widths and heights that change with the window, not with the device.
///
/// Everything here is measured against the window's own width, never against the device idiom:
/// an iPad in Split View is as narrow as a phone, and must lay out like one.
enum CassetteLayout {
    /// Card in a horizontal carousel. Wider at accessibility sizes, where 140 pt holds half a word.
    static func carouselCard(_ typeSize: DynamicTypeSize) -> CGFloat {
        typeSize.isAccessibilitySize ? 240 : 140
    }

    /// Columns of a cover grid: `regular`, or wide enough for a whole word at accessibility sizes
    /// (one on a phone, two or three on an iPad).
    static func gridColumns(_ typeSize: DynamicTypeSize, _ regular: GridItem) -> [GridItem] {
        guard typeSize.isAccessibilitySize else { return [regular] }
        return [GridItem(.adaptive(minimum: 240), spacing: regular.spacing, alignment: .top)]
    }

    /// Below this width a detail screen stacks its cover and metadata; above it, they sit
    /// side by side. Chosen to stay narrow in a half-screen Split View (~507pt) and go wide on a
    /// full iPad.
    static let wideDetailMinimum: CGFloat = 700
    /// The cover's side in the side-by-side layout, where it no longer spans the window.
    static let detailCoverSize: CGFloat = 280
    /// Artist hero on a wide window: shorter, because the width already carries the image.
    static let artistHeroHeight: CGFloat = 440
    /// Artist hero on a narrow window. Deliberately TALLER than the wide one — a phone screen is
    /// narrow and tall, so a full-bleed photo needs the height to read as a hero rather than a band.
    static let compactArtistHeroHeight: CGFloat = 680
    /// Cap on the player artwork, so a large window does not turn the cover into a poster.
    static let playerArtworkMaximum: CGFloat = 440
    /// Cap on the whole player, so its two columns stay a readable distance apart on a 13" iPad.
    static let playerContentMaximum: CGFloat = 1100
    /// Onboarding stays a column; full width would spread a handful of fields across the screen.
    static let onboardingMaximum: CGFloat = 560
    /// Pinned covers flow between these two sides, so the row refills itself at any width
    /// instead of being pinned to a column count.
    static let pinnedCoverMinimum: CGFloat = 120
    static let pinnedCoverMaximum: CGFloat = 180
    /// Side inset of Discover's titles, rows and carousels. On iPhone it is the large title's edge,
    /// the same as Home, so the tab does not sit 4 pt off its own title.
    #if os(iOS)
    static let discoverEdge: CGFloat = CassetteSpacing.l
    #else
    static let discoverEdge: CGFloat = CassetteSpacing.m
    #endif
}

// MARK: - macOS Layout

#if os(macOS)
enum CassetteMacOSLayout {
    static let heroCoverArtSize: CGFloat = 280
    /// heroHeight = heroCoverArtSize + 32 (top) + 32 (bottom padding)
    static let heroHeight: CGFloat = 344
    /// Bottom clearance for the floating BottomPlayerBar: its 50pt capsule + the 16pt
    /// bottom padding it is mounted with, plus 16pt of breathing room above it.
    /// The bar is always mounted, so this clearance is unconditional.
    static let playerBarReservedHeight: CGFloat = 82
}

/// Рейка — навигационная колонка мака. Размеры из утверждённого макета (`mac-rail-*.png`).
enum CassetteRailLayout {
    /// Свёрнутая: только иконки.
    static let collapsedWidth: CGFloat = 68
    /// Раскрытая: иконки + подписи.
    static let expandedWidth: CGFloat = 228
    /// Отступ стеклянной колонки от краёв окна; контент начинается через тот же отступ справа.
    static let windowInset: CGFloat = 8
    static let contentGap: CGFloat = 4
    /// Концентрично окну macOS 26 (у окна 26).
    static let cornerRadius: CGFloat = 18
    /// Верх кнопки раскрытия от верха рейки: под светофором.
    static let toggleTop: CGFloat = 36
    static let toggleHeight: CGFloat = 32
    static let toggleCornerRadius: CGFloat = 10
    static let toggleIconSize: CGFloat = 20
    /// Строки разделов и закреплённых стоят на этом отступе от краёв рейки.
    static let rowInset: CGFloat = 11
    static let rowHeight: CGFloat = 44
    static let rowSpacing: CGFloat = 4
    static let rowCornerRadius: CGFloat = 12
    /// Иконка от левого края строки: в свёрнутой она ровно по центру (11 + 12.5 + 21/2 = 34).
    static let iconLeading: CGFloat = 12.5
    static let iconSize: CGFloat = 21
    static let iconLabelSpacing: CGFloat = 15
    static let groupGap: CGFloat = 14
    static let separatorInset: CGFloat = 22
    static let separatorTop: CGFloat = 12
    static let pinHeight: CGFloat = 48
    static let pinSpacing: CGFloat = 2
    static let pinLeading: CGFloat = 7
    static let pinCover: CGFloat = 32
    static let pinCoverLabelSpacing: CGFloat = 9
    static let pinsTopPadding: CGFloat = 8
    static let pinsBottomPadding: CGFloat = 12
    /// Мягкий край прокрутки закреплённых.
    static let pinsFadeTop: CGFloat = 28
    static let pinsFadeBottom: CGFloat = 36
    /// Полоса у правого края, за которую тянут ширину.
    static let edgeHandleWidth: CGFloat = 7
    static let edgeGripHeight: CGFloat = 40
    static let edgeGripWidth: CGFloat = 3
    /// Обложка, которую тянут в рейку.
    static let dragPreviewSize: CGFloat = 56
    static let dragBadgeSize: CGFloat = 20
    /// Подсветка строк: выбрано, наведено, нажато.
    static let selectedFill: Double = 0.16
    static let hoverFill: Double = 0.07
    static let pressedFill: Double = 0.05
    /// Сопротивление тяги за пределами двух ширин.
    static let overdragResistance: CGFloat = 0.15
    /// Сдвиг меньше этого считается кликом, а не тягой.
    static let dragSlop: CGFloat = 3
    /// Шрифты: символ раздела, подпись раздела, название и подзаголовок закреплённого, подсказка.
    static let iconFontSize: CGFloat = 18
    static let toggleIconFontSize: CGFloat = 16
    static let labelFontSize: CGFloat = 14
    static let pinTitleFontSize: CGFloat = 13
    static let pinSubtitleFontSize: CGFloat = 12
    static let hintFontSize: CGFloat = 12
    static let sectionsTop: CGFloat = 6
    static let hintTop: CGFloat = 6
    static let pinCoverRadius: CGFloat = 7
    /// Строка, которую тянут из рейки, остаётся на месте полупрозрачной.
    static let liftedOpacity: Double = 0.25
    static let separatorOpacity: Double = 0.1
    static let gripOpacity: Double = 0.28
    /// Рейка под брошенной обложкой: светлая кромка и линия-место.
    static let dropRingWidth: CGFloat = 1.5
    static let dropRingOpacity: Double = 0.38
    static let dropLineInset: CGFloat = 16
    static let dropLineHeight: CGFloat = 2
    /// Зона у краёв закреплённых, где тянущаяся обложка прокручивает список.
    static let autoscrollZone: CGFloat = 28
    static let autoscrollStep: CGFloat = 8
    /// Где после светофора начинаются кнопки тулбара: раскрытая рейка их отодвигает.
    static let trafficLightsWidth: CGFloat = 78
}
#endif

// MARK: - View modifier: content width

struct ContentWidthModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .containerRelativeFrame(.horizontal, alignment: .center) { total, _ in
                switch total {
                case ..<900:  return min(total, 560)
                case ..<1200: return min(total, 680)
                case ..<1600: return min(total, 800)
                default:      return min(total, 960)
                }
            }
        #else
        content
        #endif
    }
}

extension View {
    func cassetteContentWidth() -> some View {
        modifier(ContentWidthModifier())
    }

    /// Hides the iOS/macOS 26 scroll-edge effect (the soft blur the system fades under top bars). Used on the
    /// immersive detail scroll views, where the cover scrolls under a transparent nav bar and the blur would
    /// otherwise flicker in/out behind it.
    @ViewBuilder
    func cassetteHideTopScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }
}

// MARK: - View modifier: cover art style

struct CassetteCoverModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .shadow(
                color: colorScheme == .dark ? .clear : .black.opacity(0.1),
                radius: 2,
                y: 1
            )
            .overlay {
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.cassetteCoverBorder, lineWidth: 1)
                }
            }
    }
}

extension View {
    /// Clips to a rounded rectangle, adds shadow in light mode and a thin border in dark mode.
    func cassetteCoverStyle(cornerRadius: CGFloat = CassetteCornerRadius.standard) -> some View {
        modifier(CassetteCoverModifier(cornerRadius: cornerRadius))
    }
}
