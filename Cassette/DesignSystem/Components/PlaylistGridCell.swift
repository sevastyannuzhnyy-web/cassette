// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import SwiftData
import SwiftSonic
import OSLog

/// Grid counterpart to the playlist row: a square cover, the name, the track count.
///
/// It carries the row's context menu and delete confirmation too — switching to the grid should
/// change how the screen looks, not what you can do on it.
struct PlaylistGridCell: View {
    let playlist: Playlist
    var onActionCompleted: (() -> Void)? = nil

    @Environment(\.appContainer) private var container
    @Environment(ArtworkImageCache.self) private var artworkImageCache
    @State private var coverImage: PlatformImage?
    @State private var showDeleteConfirm = false
    /// Drives the delete dialog's "playlist only / + downloads" choice.
    @Query private var downloadedMatches: [DownloadedPlaylist]

    init(playlist: Playlist, onActionCompleted: (() -> Void)? = nil) {
        self.playlist = playlist
        self.onActionCompleted = onActionCompleted
        let pid = playlist.id
        _downloadedMatches = Query(filter: #Predicate<DownloadedPlaylist> { $0.playlistId == pid })
    }

    private var caption: String {
        let count = String(localized: "\(playlist.songCount) tracks")
        guard let owner = playlist.foreignOwner(for: container?.serverState.activeServer?.username) else { return count }
        return "\(owner) · \(count)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            GeometryReader { geo in
                PlaylistCoverThumbnail(
                    playlistId: playlist.id,
                    serverId: nil,
                    coverArtId: playlist.coverArt ?? playlist.id,
                    title: playlist.name,
                    size: geo.size.width
                )
            }
            .aspectRatio(1, contentMode: .fit)

            Text(PlaylistDisplayName.of(playlist.name))
                .font(.cassetteCellTitle)
                .cassetteTitleLines(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: caption)
                .font(.cassetteCaption)
                .foregroundStyle(.secondary)
                .cassetteSubtitleLines()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: playlist.id) {
            coverImage = await artworkImageCache.load(coverArtId: playlist.coverArt ?? playlist.id)
        }
        .collectionContextMenu(
            itemType: .playlist,
            itemId: playlist.id,
            displayName: playlist.name,
            displaySubtitle: String(localized: "Playlist"),
            coverArtId: playlist.coverArt,
            coverImage: coverImage,
            onDelete: { showDeleteConfirm = true }
        )
        .deletePlaylistConfirmation(
            playlistName: playlist.name,
            isPresented: $showDeleteConfirm,
            hasDownloads: !downloadedMatches.isEmpty
        ) { purgeDownloads in
            Task {
                guard let container else { return }
                do {
                    try await container.playlistService.deletePlaylist(id: playlist.id, purgeDownloads: purgeDownloads)
                    onActionCompleted?()
                    container.toastService.showConfirmation(String(localized: "Playlist deleted"))
                } catch {
                    Logger.playlist.error("[PLAYLIST] delete failed id=\(playlist.id, privacy: .public): \(error.logText, privacy: .public)")
                    container.toastService.showError(String(localized: "Couldn't delete playlist. Please try again."))
                }
            }
        }
    }
}
