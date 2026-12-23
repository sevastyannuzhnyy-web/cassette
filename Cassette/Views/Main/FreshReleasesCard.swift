// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Horizontal scroll card showing personalized fresh releases from ListenBrainz.
/// Without releases yet it is a skeleton of the same height.
struct FreshReleasesCard: View {
    let releases: [AlbumRecommendation]
    let onSeeAll: () -> Void
    /// macOS only — tapped release to present in a sheet.
    var onTap: ((AlbumRecommendation) -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    private var cardWidth: CGFloat { CassetteLayout.carouselCard(typeSize) }

    var body: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            HStack {
                Text("Fresh Releases")
                    .font(.cassetteSectionTitle)
                Spacer(minLength: 0)
                if !releases.isEmpty {
                    Button(action: onSeeAll) {
                        SeeAllLabel()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, CassetteLayout.discoverEdge)

            if releases.isEmpty {
                skeletonScroll
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    CarouselStack {
                        ForEach(Array(releases.enumerated()), id: \.offset) { _, release in
                            #if os(iOS)
                            FreshReleaseAlbumCell(release: release)
                            .frame(width: cardWidth)
                            #else
                            FreshReleaseAlbumCell(release: release, onTap: { onTap?(release) })
                                .frame(width: cardWidth)
                            #endif
                        }
                        seeAllCell
                    }
                    .padding(.horizontal, CassetteLayout.discoverEdge)
                }
            }
        }
    }

    private var seeAllCell: some View {
        Button(action: onSeeAll) {
            VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        ZStack {
                            RoundedRectangle(cornerRadius: CassetteCornerRadius.standard, style: .continuous)
                                .fill(Color.cassetteAccent.opacity(0.08))
                            VStack(spacing: CassetteSpacing.xs) {
                                Image(systemName: "arrow.right.circle.fill")
                                    .font(.title)
                                    .foregroundStyle(Color.cassetteAccent)
                                Text("See all")
                                    .font(.cassetteCellTitle)
                                    .foregroundStyle(Color.cassetteAccent)
                            }
                        }
                    }
                Text("Past 90 days")
                    .font(.cassetteCaption)
                    .foregroundStyle(.secondary)
                    .cassetteSubtitleLines()
            }
            .frame(width: cardWidth)
        }
        .buttonStyle(.plain)
    }

    private var skeletonScroll: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: CassetteSpacing.s) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                        SkeletonBlock(width: cardWidth, height: cardWidth, cornerRadius: CassetteCornerRadius.standard)
                        skeletonLine(.cassetteCellTitle, width: 110, height: 12)
                        skeletonLine(.cassetteCaption, width: 80, height: 10)
                        skeletonLine(.cassetteCaption2, width: 60, height: 8)
                    }
                    .frame(width: cardWidth)
                }
            }
            .padding(.horizontal, CassetteLayout.discoverEdge)
        }
        .allowsHitTesting(false)
    }

    /// As tall as the text it stands in for, so the sections below stay put when releases arrive.
    private func skeletonLine(_ font: Font, width: CGFloat, height: CGFloat) -> some View {
        Text(verbatim: " ")
            .font(font)
            .accessibilityHidden(true)
            .overlay(alignment: .leading) { SkeletonBlock(width: width, height: height) }
    }
}

// MARK: - Cell

struct FreshReleaseAlbumCell: View {
    let release: AlbumRecommendation
    /// macOS only — called when the cell is tapped.
    var onTap: (() -> Void)? = nil

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    var body: some View {
        #if os(iOS)
        NavigationLink(value: release) {
            cellContent
        }
        .buttonStyle(.plain)
        #else
        Button(action: { onTap?() }) {
            cellContent
        }
        .buttonStyle(.plain)
        #endif
    }

    private var cellContent: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ExternalCoverView(url: release.coverArtURL) {
                        Color.secondary.opacity(0.2)
                    }
                }
                .cassetteCoverStyle()

            Text(release.title)
                .font(.cassetteCellTitle)
                .cassetteTitleLines()

            Text(release.artistName)
                .font(.cassetteCaption)
                .foregroundStyle(.secondary)
                .cassetteSubtitleLines()

            if let date = release.releaseDate {
                Text(Self.relativeFormatter.localizedString(for: date, relativeTo: Date()))
                    .font(.cassetteCaption2)
                    .foregroundStyle(.secondary)
                    .cassetteSubtitleLines()
            }
        }
    }
}
