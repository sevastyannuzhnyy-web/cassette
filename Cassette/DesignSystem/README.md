# Cassette Design System

A lightweight, token-based design system for SwiftUI. The goal is visual consistency across all screens with no magic numbers in view code.

---

## Colors

Defined in three places:

| Source | What lives there |
|--------|-----------------|
| `Assets.xcassets` | `CassetteAccent` and its variants — Xcode auto-generates `Color.cassetteAccent` etc. with light/dark variants |
| `Platform/Color+Cassette.swift` | `cassetteAccentText`, `cassetteCoverShadow`, `cassetteCoverBorder` — pure Swift constants |
| `CassetteColors.swift` | `enum CassetteColors`: accent, neutral background, text, separator and border colors |

See `CassetteColors.md` for the full palette table and usage rules.

**Critical rules:**
- `cassetteAccent` is for **primary interactive elements only** (play button, scrubber, active toggles, tappable artist name). Never on body copy or captions.
- Text and backgrounds use SwiftUI semantic colors or the neutral ones in `CassetteColors.swift` (`Color.primary`, `.secondary`, `Color(.systemBackground)`, etc.).
- Never add custom colors without updating `CassetteColors.md`.

---

## Spacing

Use `CassetteSpacing` constants everywhere. Never write a literal `CGFloat` for spacing.

```swift
enum CassetteSpacing {
    static let xs:    CGFloat = 4
    static let s:     CGFloat = 8
    static let m:     CGFloat = 12
    static let l:     CGFloat = 16   // standard padding
    static let xl:    CGFloat = 20
    static let xxl:   CGFloat = 24
    static let xxxl:  CGFloat = 32
    static let xxxxl: CGFloat = 48
}
```

---

## Adaptive layouts

`CassetteLayout` defines shared artwork sizes and width thresholds for iPad.
Album and playlist headers put metadata beside a 280pt cover when their content
area is at least 700pt wide. Narrower windows keep the stacked immersive header.
The full player uses two columns at the same threshold, and onboarding stays
within a 560pt column. Home's pinned grid adds columns as space becomes available.

## Corner Radii

```swift
enum CassetteCornerRadius {
    static let xs:       CGFloat = 4
    static let s:        CGFloat = 6
    static let standard: CGFloat = 8   // list thumbnails, buttons
    static let large:    CGFloat = 12  // cover art in detail views, mini-player card
    static let pill:     CGFloat = 999 // capsule buttons
}
```

---

## Hit targets

Every tappable glyph catches taps in at least 44×44 pt. Put `.cassetteHitTarget()` on the button label after
its visible frame and background: the glyph keeps its size, the frame grows to the minimum and the whole frame
catches the tap.

```swift
Button(action: skip) {
    Image(systemName: "forward.fill")
        .frame(width: 36, height: 36)
        .cassetteHitTarget()
}
```

---

## Typography

All font styles are `Font` extensions defined in `CassetteTypography.swift`. Use them instead of `.font(.title2)` + `.fontWeight(.semibold)` pairs.

| Token | Spec | Usage |
|-------|------|-------|
| `.cassettePlayerTitle` | `.title`, rounded, bold | Track title in FullPlayerView |
| `.cassetteDetailTitle` | `.title2`, rounded, semibold | Album/playlist name in detail header |
| `.cassetteSectionTitle` | `.headline`, rounded, semibold | Section headers in scroll views |
| `.cassetteBody` | `.body` | Body copy |
| `.cassetteCellTitle` | `.callout`, medium | Primary text in list cells |
| `.cassetteCellSubtitle` | `.subheadline` | Secondary text in list cells (artist name, owner) |
| `.cassetteCaption` | `.caption` | Metadata (year, track count, duration) |
| `.cassetteCaption2` | `.caption2` | Smallest text (footnotes, timestamps) |

Titles in list rows and cards take `.cassetteTitleLines()` instead of `.lineLimit(1)`, the line under them `.cassetteSubtitleLines()`: eight and four lines at accessibility text sizes, where one line cuts names to a few letters. Carousels take `CassetteLayout.carouselCard(_:)` for the card width and `CarouselStack` for the row, cover grids `CassetteLayout.gridColumns(_:_:)`.

## Cover-tinted screens

- A themed background goes through `Color.deepened()` (`PlaylistTheme` does it): same hue, darkened so white text reads.
- `.cassetteTopScrim(_:)` shades the area under the clock and nav buttons on iPhone; apply it outside the scroll container's `.ignoresSafeArea`.

---

## Cover Art

### `CoverArtCard`

The standard wrapper for any cover art thumbnail. Handles async loading, 1:1 clip, and adaptive shadow (light) / border (dark).

```swift
// Standard list thumbnail
CoverArtCard(id: album.coverArt ?? album.id, size: 56)

// Large detail header (album, playlist)
CoverArtCard(id: album.coverArt ?? album.id, size: 220, cornerRadius: CassetteCornerRadius.large)

// Mini-player
CoverArtCard(id: track.coverArt ?? track.id, size: 44)
```

**Do not** use `CoverArtView` directly in views and manually apply `.clipShape` + `.shadow`. Always prefer `CoverArtCard`.

**Exception**: flexible-width contexts (2-column grids) where the size is determined by geometry. Use `CoverArtView` + `.cassetteCoverStyle(cornerRadius:)` + `GeometryReader` in that case.

### `.cassetteCoverStyle(cornerRadius:)`

The view modifier that `CoverArtCard` applies internally. It clips the view and adds:
- A drop shadow in light mode
- A 1pt white-8% border in dark mode (shadows are invisible against dark backgrounds)

---

## Components

### `SongRow`

Standard track cell for album and playlist detail screens.

```swift
// Album context — shows track number
SongRow(song: song, index: index + 1)

// Playlist / search context — shows thumbnail
SongRow(song: song, index: index + 1, showCoverArt: true)

// With download badge
SongRow(song: song, index: index + 1, isDownloaded: true)

// Currently playing (accent title)
SongRow(song: song, index: index + 1, isCurrentTrack: true)
```

### `AlbumRow`

Flat list cell — 56pt thumbnail, name, artist, year.

```swift
AlbumRow(
    albumId: album.id,
    name: album.name,
    artist: album.artist,
    year: album.year,
    coverArtId: album.coverArt
)
```

Use in flat lists (search results, etc.). For grids, use `CoverArtView + cassetteCoverStyle` directly.
In a `List`, wrap it in `PinnableLink(value:)` instead of `NavigationLink`: on macOS a drag attached inside the link's label swallows its clicks.

### `ArtistRow`

List cell with an initials avatar (gradient circle). Does not attempt to load a cover art image — Subsonic servers rarely supply artist artwork.

```swift
ArtistRow(artist: artist)
```

### `PlayButton`

The primary "Play" action button — accent capsule, white label, `play.fill` icon.

```swift
PlayButton(action: {
    Task { await container?.play(songs) }
}, isDisabled: songs.isEmpty)
```

Pairs with an icon-only download/cancel button in the same `HStack`.

### `EmptyStateView`

Used for error states, empty libraries, and empty search. Replace all `ContentUnavailableView` usages with this.

```swift
// Error state: takes a UserFacingError; no Retry button when retrying can't help
EmptyStateView(error: error) { Task { await vm.load() } }

// Empty state, no action
EmptyStateView(systemImage: "music.mic", title: "No Artists")
```

The title alone should do: pass `subtitle` only when the reader has to act on it.

### `SectionHeader`

SF Pro Rounded semibold header for use inside scroll views (not inside `List`/`Section` headers).

```swift
SectionHeader("Recent Albums")
```

---

## Adding a new component

1. Create `DesignSystem/Components/MyComponent.swift` with the MPL-2.0 header.
2. Use only design system tokens (no magic numbers, no hardcoded colors).
3. Add a `#Preview` block.
4. Document it in this file under **Components**.

## Adding a new color

1. Add the color set to `Assets.xcassets` with both Any and Dark Appearance variants.
2. Add a row to the palette table in `CassetteColors.md` with permitted uses.
3. Do **not** add a manual `Color` extension — Xcode generates `Color.<assetName>` automatically.
