// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

// MARK: - Typography tokens
//
// Design rules:
//   • SF Pro Rounded is used only for headings that need emphasis (player title, detail headers).
//     Body, cells, and captions stay in SF Pro Default to avoid a "kids app" feel.
//   • All sizes come from Dynamic Type styles — no hardcoded points — so they scale
//     with the user's accessibility text size setting.
//   • Font.weight is always set explicitly; never rely on the Dynamic Type default weight.

extension Font {
    // MARK: Headings (SF Pro Rounded)

    /// Full-player track title. ~28pt. Rounded, bold.
    static let cassettePlayerTitle = Font.system(.title, design: .rounded, weight: .bold)

    /// Album or artist name in detail-screen headers. ~22pt. Rounded, semibold.
    static let cassetteDetailTitle = Font.system(.title2, design: .rounded, weight: .semibold)

    /// Section header labels (e.g. "Albums", "Tracks"). ~17pt. Rounded, semibold.
    static let cassetteSectionTitle = Font.system(.headline, design: .rounded, weight: .semibold)

    // MARK: Body & cells (SF Pro Default)

    /// Standard readable body. ~17pt. Regular.
    static let cassetteBody = Font.system(.body, design: .default, weight: .regular)

    /// Primary label in list cells (track title, album name). ~16pt. Semibold.
    static let cassetteCellTitle = Font.system(.callout, design: .default, weight: .semibold)

    /// Secondary label in cells (artist name below track title). ~15pt. Regular.
    static let cassetteCellSubtitle = Font.system(.subheadline, design: .default, weight: .regular)

    /// Tertiary metadata (duration, year, genre). ~12pt. Regular.
    static let cassetteCaption = Font.system(.caption, design: .default, weight: .regular)

    /// Very small labels (track count badge, etc.). ~11pt. Regular.
    static let cassetteCaption2 = Font.system(.caption2, design: .default, weight: .regular)

    // MARK: Lyrics

    /// Lyric line text in the full-player lyrics view. ~28pt. Rounded, semibold.
    static let cassetteLyricsLine = Font.system(.title, design: .rounded, weight: .semibold)

    /// Translation under a lyric line. ~17pt. Medium.
    static let cassetteLyricsTranslation = Font.system(.body, design: .default, weight: .medium)

    // MARK: Wave
    //
    // The wave screen's track title is set like a poster: SF Pro Expanded, heavy, sized to fit
    // the whole title (96→34 pt on Mac, 40→24 on iPhone). Everything around it stays at normal
    // width so it does not compete. Mac sizes are fixed: its Dynamic Type styles are ~4 pt
    // smaller than the iPhone's and the screen is laid out for 1440×900.

    /// Wave track title. SF Pro Expanded, heavy, at a size fitted to the title.
    static func cassetteWaveTitle(size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.expanded)
    }

    #if os(macOS)
    /// Wave artist line. 22 pt semibold.
    static let cassetteWaveArtist = Font.system(size: 22, weight: .semibold)
    /// Wave explanation text («Почему этот трек», Claude). 17 pt.
    static let cassetteWaveBody = Font.system(size: 17, weight: .regular)
    /// Wave meta line and «Дальше». 15 pt.
    static let cassetteWaveMeta = Font.system(size: 15, weight: .regular)
    /// Wave labels, edition tail, small buttons. 13 pt semibold.
    static let cassetteWaveLabel = Font.system(size: 13, weight: .semibold)
    /// Wave map buttons. 14 pt semibold.
    static let cassetteWaveChip = Font.system(size: 14, weight: .semibold)
    /// Wave times under the progress bar. 13 pt tabular.
    static let cassetteWaveTime = Font.system(size: 13, weight: .regular).monospacedDigit()
    #else
    static let cassetteWaveArtist = Font.system(.headline, design: .default, weight: .semibold)
    static let cassetteWaveBody = Font.system(.subheadline, design: .default, weight: .regular)
    static let cassetteWaveMeta = Font.system(.footnote, design: .default, weight: .regular)
    static let cassetteWaveLabel = Font.system(.footnote, design: .default, weight: .semibold)
    static let cassetteWaveChip = Font.system(.caption, design: .default, weight: .semibold)
    static let cassetteWaveTime = Font.system(.caption, design: .default, weight: .regular).monospacedDigit()
    #endif
}

// MARK: - List titles

private struct CassetteTextLines: ViewModifier {
    let regular: Int
    let accessibility: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        if typeSize.isAccessibilitySize {
            // Names carry no language of their own, so a long word broke mid-syllable without a hyphen.
            content.lineLimit(accessibility).typesettingLanguage(Locale.current.language)
        } else {
            content.lineLimit(regular)
        }
    }
}

extension View {
    /// Title of a list row or card: one line (or `regular`), six at accessibility sizes, where
    /// fewer cut names to a couple of words.
    func cassetteTitleLines(_ regular: Int = 1) -> some View {
        modifier(CassetteTextLines(regular: regular, accessibility: 6))
    }

    /// The line under a title (artist, owner, date): one line, four at accessibility sizes.
    func cassetteSubtitleLines() -> some View {
        modifier(CassetteTextLines(regular: 1, accessibility: 4))
    }
}
