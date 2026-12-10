// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI
import OSLog

// MARK: - Context menu preview views
// Internal (not private) so SongRow can reference SongContextPreview directly.

struct CollectionContextPreview: View {
    let coverImage: PlatformImage?
    let displayName: String
    let displaySubtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.m) {
            Group {
                if let coverImage {
                    Image(platformImage: coverImage)
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                } else {
                    Rectangle()
                        .fill(.secondary.opacity(0.15))
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 60))
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(maxWidth: 280, maxHeight: 280)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                Text(displayName)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if !displaySubtitle.isEmpty {
                    Text(displaySubtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(CassetteSpacing.l)
        .frame(width: 320)
    }
}

struct SongContextPreview: View {
    let coverImage: PlatformImage?
    let song: DisplayableSong

    var body: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.m) {
            Group {
                if let coverImage {
                    Image(platformImage: coverImage)
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                } else {
                    Rectangle()
                        .fill(.secondary.opacity(0.15))
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: 60))
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(maxWidth: 240, maxHeight: 240)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                Text(song.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let artist = song.artist {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let albumName = song.albumName {
                    Text(albumName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(CassetteSpacing.l)
        .frame(width: 280)
    }
}

// MARK: - Song context menu

/// The long-press items of a song, the same in every list: play, queue, mix, share, playlist,
/// favourite. `extra` slots list-specific items (download, remove from playlist) before favourite.
struct SongMenuItems<Extra: View>: View {
    let song: DisplayableSong
    let isFavorite: Bool
    /// Replaces "Play" (the wave starts from the track instead of playing it alone).
    var onPlay: (() -> Void)? = nil
    var onAddToPlaylist: ((DisplayableSong) -> Void)? = nil
    @ViewBuilder var extra: () -> Extra

    @Environment(\.appContainer) private var container

    private var isOnline: Bool { container?.serverState.isOnline == true }

    var body: some View {
        Button {
            if let onPlay { return onPlay() }
            Task {
                do {
                    try await container?.playerService.play(tracks: [song], startIndex: 0)
                } catch {
                    Logger.player.error("[PLAYBACK] play failed: \(error, privacy: .public)")
                }
            }
        } label: {
            Label("Play", systemImage: "play.fill")
        }

        Button {
            Task { await container?.playerService.playNext(song) }
        } label: {
            Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }

        Button {
            Task { await container?.playerService.addToQueue(song) }
        } label: {
            Label("Add to Queue", systemImage: "text.append")
        }

        Button {
            startInstantMix(from: .song(id: song.id), using: container, startingWith: song)
        } label: {
            Label("Instant Mix", systemImage: instantMixSymbol)
        }

        Divider()

        SongShareButton(song: song)

        Divider()

        Button {
            onAddToPlaylist?(song)
        } label: {
            Label("Add to Playlist...", systemImage: "music.note.list")
        }
        .disabled(!isOnline)

        extra()

        Divider()

        Button {
            let fav = isFavorite
            Task {
                if fav {
                    try? await container?.favoritesService.unstar(itemType: .song, itemId: song.id)
                } else {
                    try? await container?.favoritesService.star(itemType: .song, itemId: song.id)
                }
            }
        } label: {
            Label(
                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: isFavorite ? "star.slash" : "star"
            )
        }
        .disabled(!isOnline)
    }
}

extension SongMenuItems where Extra == EmptyView {
    init(song: DisplayableSong, isFavorite: Bool, onPlay: (() -> Void)? = nil,
         onAddToPlaylist: ((DisplayableSong) -> Void)? = nil) {
        self.init(song: song, isFavorite: isFavorite, onPlay: onPlay, onAddToPlaylist: onAddToPlaylist) { EmptyView() }
    }
}

// MARK: - Collection context menu (albums and playlists)

/// Adds Play / Shuffle / Play Next / Add to Queue (when songs are provided),
/// Pin / Unpin, and Favorite (when favoriteType is non-nil) for albums and playlists.
/// `songs` defaults to empty — omit it on list rows where tracks aren't pre-loaded.
/// `favoriteType` is nil for playlists (Subsonic does not support playlist starring).
struct CollectionContextMenuModifier: ViewModifier {
    let itemType: PinnedItemType
    let itemId: String
    let displayName: String
    let displaySubtitle: String
    let coverArtId: String?
    let coverImage: PlatformImage?
    let songs: [DisplayableSong]
    let favoriteType: FavoriteType?
    let onEdit: (() -> Void)?
    let onDelete: (() -> Void)?

    @Environment(\.appContainer) private var container

    private var pinRef: PinRef {
        PinRef(
            itemType: itemType, itemId: itemId,
            displayName: displayName, displaySubtitle: displaySubtitle,
            coverArtId: coverArtId
        )
    }

    private var isFavorite: Bool {
        guard let ft = favoriteType else { return false }
        return container?.favoritesService.isFavorite(itemType: ft, itemId: itemId) == true
    }

    func body(content: Content) -> some View {
        content
            .cassettePinDraggable(pinRef)
            .contextMenu {
                if !songs.isEmpty {
                    Button {
                        Task {
                            do {
                                try await container?.playerService.play(tracks: songs, startIndex: 0)
                            } catch {
                                Logger.player.error("[PLAYBACK] play failed: \(error, privacy: .public)")
                            }
                        }
                    } label: {
                        Label("Play", systemImage: "play.fill")
                    }

                    Button {
                        Task {
                            do {
                                try await container?.playerService.playShuffled(tracks: songs)
                            } catch {
                                Logger.player.error("[PLAYBACK] play failed: \(error, privacy: .public)")
                            }
                        }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }

                    Button {
                        Task { await container?.playerService.playNext(songs) }
                    } label: {
                        Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }

                    Button {
                        Task { await container?.playerService.addToQueue(songs) }
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }

                    Divider()
                }

                // Instant Mix seeds from the album itself (similarity), so only albums — not playlists.
                if itemType == .album {
                    Button {
                        startInstantMix(from: .album(id: itemId), using: container)
                    } label: {
                        Label("Instant Mix", systemImage: instantMixSymbol)
                    }

                    Divider()
                }

                PinMenuButton(ref: pinRef)

                if favoriteType != nil {
                    Divider()

                    Button {
                        guard let ft = favoriteType else { return }
                        let fav = isFavorite
                        Task {
                            if fav {
                                try? await container?.favoritesService.unstar(itemType: ft, itemId: itemId)
                            } else {
                                try? await container?.favoritesService.star(itemType: ft, itemId: itemId)
                            }
                        }
                    } label: {
                        Label(
                            isFavorite ? "Remove from Favorites" : "Add to Favorites",
                            systemImage: isFavorite ? "star.slash" : "star"
                        )
                    }
                }

                if onEdit != nil || onDelete != nil {
                    Divider()
                }

                if let onEdit {
                    Button { onEdit() } label: { Label("Edit Playlist", systemImage: "pencil") }
                }

                if let onDelete {
                    Button(role: .destructive) { onDelete() } label: { Label("Delete Playlist", systemImage: "trash") }
                }
            } preview: {
                CollectionContextPreview(
                    coverImage: coverImage,
                    displayName: displayName,
                    displaySubtitle: displaySubtitle
                )
            }
    }
}

// MARK: - Lazy collection context menu (albums without pre-loaded songs)

/// Like CollectionContextMenuModifier but fetches songs on-demand when a play action is tapped.
/// Use when tracks are not pre-loaded (e.g., Recently Added albums in HomeView).
struct LazyCollectionContextMenuModifier: ViewModifier {
    let itemType: PinnedItemType
    let itemId: String
    let displayName: String
    let displaySubtitle: String
    let coverArtId: String?
    let coverImage: PlatformImage?
    let favoriteType: FavoriteType?
    let songLoader: () async throws -> [DisplayableSong]

    @Environment(\.appContainer) private var container

    private var pinRef: PinRef {
        PinRef(
            itemType: itemType, itemId: itemId,
            displayName: displayName, displaySubtitle: displaySubtitle,
            coverArtId: coverArtId
        )
    }

    private var isFavorite: Bool {
        guard let ft = favoriteType else { return false }
        return container?.favoritesService.isFavorite(itemType: ft, itemId: itemId) == true
    }

    func body(content: Content) -> some View {
        content
            .cassettePinDraggable(pinRef)
            .contextMenu {
                Button {
                    Task {
                        guard let songs = try? await songLoader(), !songs.isEmpty else { return }
                        do {
                            try await container?.playerService.play(tracks: songs, startIndex: 0)
                        } catch {
                            Logger.player.error("[PLAYBACK] play failed: \(error, privacy: .public)")
                        }
                    }
                } label: {
                    Label("Play", systemImage: "play.fill")
                }

                Button {
                    Task {
                        guard let songs = try? await songLoader(), !songs.isEmpty else { return }
                        do {
                            try await container?.playerService.playShuffled(tracks: songs)
                        } catch {
                            Logger.player.error("[PLAYBACK] play failed: \(error, privacy: .public)")
                        }
                    }
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }

                Button {
                    Task {
                        guard let songs = try? await songLoader(), !songs.isEmpty else { return }
                        await container?.playerService.playNext(songs)
                    }
                } label: {
                    Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }

                Button {
                    Task {
                        guard let songs = try? await songLoader(), !songs.isEmpty else { return }
                        await container?.playerService.addToQueue(songs)
                    }
                } label: {
                    Label("Add to Queue", systemImage: "text.append")
                }

                Divider()

                // Instant Mix seeds from the album itself (similarity), so only albums — not playlists.
                if itemType == .album {
                    Button {
                        startInstantMix(from: .album(id: itemId), using: container)
                    } label: {
                        Label("Instant Mix", systemImage: instantMixSymbol)
                    }

                    Divider()
                }

                PinMenuButton(ref: pinRef)

                if favoriteType != nil {
                    Divider()

                    Button {
                        guard let ft = favoriteType else { return }
                        let fav = isFavorite
                        Task {
                            if fav {
                                try? await container?.favoritesService.unstar(itemType: ft, itemId: itemId)
                            } else {
                                try? await container?.favoritesService.star(itemType: ft, itemId: itemId)
                            }
                        }
                    } label: {
                        Label(
                            isFavorite ? "Remove from Favorites" : "Add to Favorites",
                            systemImage: isFavorite ? "star.slash" : "star"
                        )
                    }
                }
            } preview: {
                CollectionContextPreview(
                    coverImage: coverImage,
                    displayName: displayName,
                    displaySubtitle: displaySubtitle
                )
            }
    }
}

// MARK: - Pin / unpin

/// Одно действие закрепления на все входы: пункт меню, бросок обложки в рейку, «Вернуть» в тосте.
@MainActor
enum PinActions {
    #if os(macOS)
    static let pinLabel = "Закрепить в рейке"
    static let pinnedMessage = "Закреплено в рейке"
    #else
    static let pinLabel = "Закрепить"
    static let pinnedMessage = "Закреплено"
    #endif
    static let unpinLabel = "Открепить"

    /// Закрепляет на `index` (nil — в конец). Уже закреплённое не трогает: порядок меняет сама рейка.
    static func pin(_ ref: PinRef, at index: Int? = nil, container: AppContainer?) {
        guard let container, let serverId = container.serverState.activeServer?.id else { return }
        let pins = container.pinService
        guard !pins.isPinned(itemType: ref.itemType, itemId: ref.itemId) else { return }
        do {
            try pins.pin(
                itemType: ref.itemType, itemId: ref.itemId,
                displayName: ref.displayName, displaySubtitle: ref.displaySubtitle,
                coverArtId: ref.coverArtId, serverId: serverId, at: index
            )
            HapticFeedback.success.trigger()
            container.toastService.showConfirmation(pinnedMessage, subtitle: ref.displayName, coverArtId: ref.coverArtId)
        } catch {
            HapticFeedback.warning.trigger()
            container.toastService.showError(error.localizedDescription)
            Logger.pin.error("PinActions: pin failed — \(error)")
        }
    }

    /// Открепляет и предлагает «Вернуть» на прежнее место.
    static func unpin(itemType: PinnedItemType, itemId: String, container: AppContainer?) {
        guard let container,
              let snapshot = container.pinService.unpin(itemType: itemType, itemId: itemId) else { return }
        HapticFeedback.light.trigger()
        container.toastService.showConfirmation(
            "Откреплено",
            subtitle: snapshot.displayName,
            coverArtId: snapshot.coverArtId,
            action: .restorePin(snapshot)
        )
    }

    static func restore(_ snapshot: PinSnapshot, container: AppContainer?) {
        guard let container else { return }
        do {
            try container.pinService.restore(snapshot)
        } catch {
            container.toastService.showError(error.localizedDescription)
            Logger.pin.error("PinActions: restore failed — \(error)")
        }
    }
}

/// «Закрепить» / «Открепить» в меню альбома или плейлиста.
private struct PinMenuButton: View {
    let ref: PinRef
    @Environment(\.appContainer) private var container

    var body: some View {
        if container?.pinService.isPinned(itemType: ref.itemType, itemId: ref.itemId) == true {
            Button {
                PinActions.unpin(itemType: ref.itemType, itemId: ref.itemId, container: container)
            } label: {
                Label(PinActions.unpinLabel, systemImage: "pin.slash")
            }
        } else {
            Button {
                PinActions.pin(ref, container: container)
            } label: {
                Label(PinActions.pinLabel, systemImage: "pin")
            }
        }
    }
}

#if os(macOS)
/// Обложка у курсора, пока альбом тянут в рейку. Читает кэш сама: карточка-источник не должна
/// подписываться на кэш обложек ради картинки, которая нужна только на время тяги.
struct PinDragPreview: View {
    let ref: PinRef
    @Environment(ArtworkImageCache.self) private var artworkCache: ArtworkImageCache?

    var body: some View {
        let size = CassetteRailLayout.dragPreviewSize
        let badge = CassetteRailLayout.dragBadgeSize
        ZStack(alignment: .topTrailing) {
            Group {
                if let image = artworkCache?.cachedImage(for: ref.coverArtId ?? ref.itemId) {
                    Image(platformImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(.secondary.opacity(0.3))
                        .overlay {
                            Image(systemName: ref.itemType == .album ? "square.stack" : "music.note.list")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard))

            // «+» только когда тянут извне: из рейки это перестановка, а не новое закрепление.
            if !ref.fromRail {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(width: badge, height: badge)
                    .background(Circle().fill(.white))
                    .offset(x: badge / 3, y: -badge / 3)
            }
        }
        .padding(badge / 3)
    }
}
#endif

// MARK: - View extensions

extension View {
    /// Обложку альбома или плейлиста можно утащить в рейку. На iOS ничего не делает:
    /// там закрепляют меню, а тяга спорила бы с долгим нажатием.
    @ViewBuilder
    func cassettePinDraggable(_ ref: PinRef) -> some View {
        #if os(macOS)
        draggable(ref) { PinDragPreview(ref: ref) }
        #else
        self
        #endif
    }

    /// - Parameters:
    ///   - coverImage: Pre-loaded image from ArtworkImageCache. Pass nil to show a placeholder.
    ///   - songs: Pre-loaded tracks. Pass `[]` (default) on list rows to hide play actions.
    ///   - favoriteType: Pass `.album` for albums; `nil` for playlists (not supported by Subsonic).
    func collectionContextMenu(
        itemType: PinnedItemType,
        itemId: String,
        displayName: String,
        displaySubtitle: String = "",
        coverArtId: String? = nil,
        coverImage: PlatformImage? = nil,
        songs: [DisplayableSong] = [],
        favoriteType: FavoriteType? = nil,
        onEdit: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil
    ) -> some View {
        modifier(CollectionContextMenuModifier(
            itemType: itemType,
            itemId: itemId,
            displayName: displayName,
            displaySubtitle: displaySubtitle,
            coverArtId: coverArtId,
            coverImage: coverImage,
            songs: songs,
            favoriteType: favoriteType,
            onEdit: onEdit,
            onDelete: onDelete
        ))
    }

    /// Variant for items where songs must be fetched on demand.
    /// `songLoader` is called lazily when a play action is tapped.
    func lazyCollectionContextMenu(
        itemType: PinnedItemType,
        itemId: String,
        displayName: String,
        displaySubtitle: String = "",
        coverArtId: String? = nil,
        coverImage: PlatformImage? = nil,
        favoriteType: FavoriteType? = nil,
        songLoader: @escaping () async throws -> [DisplayableSong]
    ) -> some View {
        modifier(LazyCollectionContextMenuModifier(
            itemType: itemType,
            itemId: itemId,
            displayName: displayName,
            displaySubtitle: displaySubtitle,
            coverArtId: coverArtId,
            coverImage: coverImage,
            favoriteType: favoriteType,
            songLoader: songLoader
        ))
    }
}
