// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Flat list cell for an album — cover 56pt, name, then artist and year.
/// Used in search results and any flat album list (not grids; see ArtistDetailView).
struct AlbumRow: PinnableRow {
    let albumId: String
    let name: String
    let artist: String?
    let year: Int?
    let coverArtId: String?

    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @State private var coverImage: PlatformImage?

    var pinRef: PinRef {
        PinRef(itemType: .album, itemId: albumId, displayName: name, displaySubtitle: artist ?? "", coverArtId: coverArtId)
    }

    var body: some View {
        HStack(spacing: CassetteSpacing.m) {
            CoverArtCard(id: coverArtId ?? albumId, size: 56)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.cassetteCellTitle)
                    .foregroundStyle(.primary)
                    .cassetteTitleLines()
                // The year drops to its own line rather than cut the artist short.
                ViewThatFits(in: .horizontal) {
                    subtitle([[artist, year.map(String.init)].compactMap(\.self).joined(separator: " · ")])
                    subtitle([artist, year.map(String.init)].compactMap(\.self))
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, CassetteSpacing.xs)
        .contentShape(Rectangle())
        .task(id: albumId) {
            coverImage = await artworkImageCache.load(coverArtId: coverArtId ?? albumId)
        }
        .collectionContextMenu(
            itemType: .album,
            itemId: albumId,
            displayName: name,
            displaySubtitle: artist ?? "",
            coverArtId: coverArtId,
            coverImage: coverImage,
            favoriteType: .album,
            dragsToRail: false
        )
    }

    private func subtitle(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(lines.filter { !$0.isEmpty }, id: \.self) { line in
                Text(verbatim: line)
                    .font(.cassetteCellSubtitle)
                    .foregroundStyle(.secondary)
                    .cassetteSubtitleLines()
            }
        }
    }
}

#Preview {
    List {
        AlbumRow(albumId: "1", name: "Golden Hour", artist: "JVKE", year: 2022, coverArtId: nil)
        AlbumRow(albumId: "2", name: "Short n' Sweet", artist: "Sabrina Carpenter", year: 2024, coverArtId: nil)
        AlbumRow(albumId: "3", name: "Radical Optimism", artist: nil, year: nil, coverArtId: nil)
    }
    .listStyle(.plain)
}
