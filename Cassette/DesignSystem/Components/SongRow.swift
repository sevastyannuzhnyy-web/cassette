// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

/// Standard track cell for album and playlist detail screens.
///
/// - `showCoverArt`: show a 44pt thumbnail (useful in playlist context where tracks
///   may come from different albums). Default `false` for album tracks.
struct SongRow: View {
    let song: DisplayableSong
    let index: Int
    var showCoverArt: Bool = false
    /// Show the artist as the subtitle. Default true; pass false where the artist is implied (e.g. the artist
    /// detail page) so the row isn't redundant.
    var showArtist: Bool = true
    var isFavorite: Bool = false
    var titleColor: Color = .primary
    var secondaryColor: Color = .secondary
    /// Track number and duration. On a themed page they stay readable (white 0.62), elsewhere quieter.
    private var tertiaryColor: Color { secondaryColor.opacity(secondaryColor == .secondary ? 0.6 : 0.86) }
    let onDownload: (() -> Void)?
    let onRemoveDownload: (() -> Void)?
    var isDownloading: Bool = false
    var onRemoveFromPlaylist: (() -> Void)? = nil
    var onAddToPlaylist: ((DisplayableSong) -> Void)? = nil

    @Environment(\.appContainer) private var container
    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @Environment(\.cassettePlayingAccent) private var playingAccent
    @State private var coverImage: PlatformImage?
    #if os(macOS)
    @State private var isHovered = false
    #endif

    init(song: DisplayableSong, index: Int, showCoverArt: Bool = false, showArtist: Bool = true, isFavorite: Bool = false, titleColor: Color = .primary, secondaryColor: Color = .secondary, onDownload: (() -> Void)? = nil, onRemoveDownload: (() -> Void)? = nil, isDownloading: Bool = false, onRemoveFromPlaylist: (() -> Void)? = nil, onAddToPlaylist: ((DisplayableSong) -> Void)? = nil) {
        self.song = song
        self.index = index
        self.showCoverArt = showCoverArt
        self.showArtist = showArtist
        self.isFavorite = isFavorite
        self.titleColor = titleColor
        self.secondaryColor = secondaryColor
        self.onDownload = onDownload
        self.onRemoveDownload = onRemoveDownload
        self.isDownloading = isDownloading
        self.onRemoveFromPlaylist = onRemoveFromPlaylist
        self.onAddToPlaylist = onAddToPlaylist
    }

    private var isCurrentTrack: Bool { container?.playerState.currentTrack?.id == song.id }
    private var isPlaying: Bool { container?.playerState.playbackState == .playing }

    var body: some View {
        HStack(spacing: CassetteSpacing.s) {
            if showCoverArt {
                CoverArtCard(id: song.coverArtId ?? song.id, size: 44)
                    .overlay {
                        // Now-playing equalizer over the thumbnail (with a scrim) for the current track —
                        // restores the playing cue lost when rows switched to album thumbnails (showCoverArt).
                        if isCurrentTrack {
                            ZStack {
                                Color.black.opacity(0.45)
                                NowPlayingBarsIndicator(isPlaying: isPlaying)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard))
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if isFavorite {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(playingAccent)
                                .padding(3)
                                .accessibilityLabel("Favorite")
                        }
                    }
            } else {
                ZStack {
                    if isCurrentTrack {
                        NowPlayingBarsIndicator(isPlaying: isPlaying)
                    } else {
                        Text("\(song.trackNumber ?? index)")
                            #if os(macOS)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            #else
                            .font(.cassetteCaption)
                            .foregroundStyle(tertiaryColor)
                            #endif
                            .opacity(isFavorite ? 0 : 1)
                        if isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundStyle(playingAccent)
                                .accessibilityLabel("Favorite")
                        }
                    }
                }
                .frame(width: 28, alignment: .trailing)
                .monospacedDigit()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    #if os(macOS)
                    .font(.system(size: 14, weight: .regular))
                    #else
                    .font(.cassetteCellTitle)
                    #endif
                    .foregroundStyle(isCurrentTrack ? playingAccent : titleColor)
                    .cassetteTitleLines()
                if showArtist, let artist = song.artist {
                    Text(artist)
                        #if os(macOS)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        #else
                        .font(.cassetteCaption)
                        .foregroundStyle(secondaryColor)
                        #endif
                        .cassetteSubtitleLines()
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: CassetteSpacing.s) {
                if song.isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.cassetteCaption)
                        .foregroundStyle(tertiaryColor)
                        .accessibilityLabel(Text(verbatim: "Скачано"))
                } else if isDownloading {
                    ProgressView()
                        .scaleEffect(0.7)
                        .frame(width: 16, height: 16)
                }
                if song.duration > 0 {
                    Text(Duration.seconds(song.duration).formatted(.time(pattern: .minuteSecond)))
                        #if os(macOS)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        #else
                        .font(.cassetteCaption)
                        .foregroundStyle(tertiaryColor)
                        // Время растёт меньше названия: ширина строки нужнее ему.
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        #endif
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, CassetteSpacing.s)
        #if os(macOS)
        .padding(.trailing, CassetteSpacing.s)
        #endif
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        #if os(macOS)
        .background(isHovered ? Color.primary.opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
        #endif
        .task(id: song.id) {
            coverImage = await artworkImageCache.load(coverArtId: song.coverArtId ?? song.id)
        }
        .contextMenu {
            SongMenuItems(song: song, isFavorite: isFavorite, onAddToPlaylist: onAddToPlaylist) {
                if let action = onRemoveFromPlaylist {
                    Divider()
                    Button(role: .destructive, action: action) {
                        Label("Remove from Playlist", systemImage: "minus.circle")
                    }
                }

                if !song.isDownloaded && !isDownloading, let action = onDownload {
                    Button(action: action) {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                }

                if song.isDownloaded, let action = onRemoveDownload {
                    Button(role: .destructive, action: action) {
                        Label("Remove Download", systemImage: "trash")
                    }
                }
            }
        } preview: {
            SongContextPreview(coverImage: coverImage, song: song)
        }
    }
}
