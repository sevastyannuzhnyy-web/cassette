# Cassette Color System

## Palette overview

One accent (cinnabar); backgrounds and text are neutral system colors.

| Token | Light | Dark | Permitted uses |
|-------|-------|------|----------------|
| `CassetteAccent` | `#D63A0C` | `#FF6B57` | Play button, scrubber progress, active shuffle/repeat toggle, tappable artist name |
| `CassetteAccentBackground` | `#FCEBE5` | `#3A1A13` | Accent-tinted surface |
| `CassetteAccentForeground` | `#B92F08` | `#FF8A78` | Content on an accent-tinted surface |
| `CassetteAccentSecondary` | `#F08A6C` | `#FFA594` | Swipe action tint; hero icons on album and playlist pages in dark mode |
| `cassetteAccentText` | white | white | Text/icons placed on an accent-filled surface |
| `cassetteCoverShadow` | black 15% | | Shadow on cover art in light mode |
| `cassetteCoverBorder` | | white 8% | Thin border on cover art in dark mode (replaces invisible shadow) |

The widget extension has its own `CassetteAccent` color set in `fr.mathieu-dubart.CassetteWidgets/Assets.xcassets`: change the accent in both places.
On a widget background under white text use the light variant in both themes: white on `#FF6B57` is unreadable.

## Rules

1. **`cassetteAccent` is strictly for primary interactive elements.** It must never appear on body copy, captions, metadata labels, section headers, or timestamps.
2. **Text and backgrounds use SwiftUI semantic colors** (`Color.primary`, `Color.secondary`, `Color(.systemBackground)`, etc.) or the neutral ones in `CassetteColors.swift`. Do not add custom colors for text or backgrounds unless there is a concrete, justified need.
3. **Do not add new custom colors without updating this document.**

## Dark mode behavior

- Shadows on cover art are invisible against dark backgrounds. Use `.cassetteCoverStyle()` on all cover art views — it automatically switches to a 1pt border in dark mode.

## Adding a new color

1. Add the color set to `Assets.xcassets` with both Any and Dark Appearance variants.
2. Add a usage rule to this table.
3. Do not add a manual `Color` extension — Xcode generates `Color.<assetName>` automatically.
