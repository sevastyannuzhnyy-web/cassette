// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation

// MARK: - Player navigation helpers

func postNavigateToAlbum(track: DisplayableSong) {
    guard let albumId = track.albumId else { return }
    NotificationCenter.default.post(
        name: .cassetteNavigateToAlbum,
        object: nil,
        userInfo: [
            "albumId":   albumId,
            "albumName": track.albumName ?? "",
            "artist":    track.artist ?? "",
            "coverArtId": track.coverArtId as Any
        ]
    )
}

func postNavigateToArtist(track: DisplayableSong) {
    guard let artistId = track.artistId else { return }
    postNavigateToArtist(artistId: artistId, artistName: track.artist ?? "", coverArtId: track.coverArtId)
}

func postNavigateToArtist(artistId: String, artistName: String, coverArtId: String?) {
    NotificationCenter.default.post(
        name: .cassetteNavigateToArtist,
        object: nil,
        userInfo: [
            "artistId":   artistId,
            "artistName": artistName,
            "coverArtId": coverArtId as Any
        ]
    )
}

func postNavigateToPlaylist(playlistId: String, name: String, coverArtId: String?) {
    NotificationCenter.default.post(
        name: .cassetteNavigateToPlaylist,
        object: nil,
        userInfo: [
            "playlistId": playlistId,
            "name":       name,
            "coverArtId": coverArtId as Any
        ]
    )
}

/// A playlist was deleted (server-confirmed) from a detail surface. The playlist list observes this to reload,
/// so the deleted playlist disappears on return without a manual refresh — and without an `.onAppear` reload.
func postPlaylistDeleted() {
    NotificationCenter.default.post(name: .cassettePlaylistDeleted, object: nil)
}

/// Тап по плитке виджета. При холодном старте вкладок ещё нет: элемент ждёт, пока они появятся и заберут его.
@MainActor
enum WidgetLink {
    private static var pending: SharedPinnedItem?

    static func open(_ item: SharedPinnedItem, center: NotificationCenter = .default) {
        pending = item
        center.post(name: .cassetteOpenWidgetLink, object: nil)
    }

    static func take() -> SharedPinnedItem? {
        defer { pending = nil }
        return pending
    }
}

extension Notification.Name {
    static let cassetteOpenWidgetLink = Notification.Name("cassette.openWidgetLink")
    static let cassetteTogglePlayPause = Notification.Name("cassette.togglePlayPause")
    static let cassetteSkipNext = Notification.Name("cassette.skipNext")
    static let cassetteSkipPrevious = Notification.Name("cassette.skipPrevious")
    static let cassetteFocusSearch = Notification.Name("cassette.focusSearch")
    static let cassetteToggleShuffle = Notification.Name("cassette.toggleShuffle")
    static let cassetteToggleRepeat = Notification.Name("cassette.toggleRepeat")
    static let cassetteToggleQueue = Notification.Name("cassette.toggleQueue")
    /// Posted by the Playback menu shortcut; the macOS root view owns the toggle.
    static let cassetteToggleFavorite = Notification.Name("cassette.toggleFavorite")
    /// Posted by FavoritesService on the main thread after every successful star/unstar (object nil),
    /// so the player surfaces and the Wave re-read it instead of guessing when their copy went stale.
    static let cassetteFavoriteDidChange = Notification.Name("cassette.favoriteDidChange")
    /// Posted by DownloadService when a person asks for a song (swipe, album, playlist), with
    /// `songId` and `serverId` in userInfo: the Favorites keeper stops treating that file as its own.
    nonisolated static let cassetteSongDownloadRequested = Notification.Name("cassette.songDownloadRequested")
    static let cassetteSeekBackward = Notification.Name("cassette.seekBackward")
    static let cassetteSeekForward = Notification.Name("cassette.seekForward")
    static let cassetteOpenFullPlayer = Notification.Name("cassette.openFullPlayer")
    static let cassetteOpenFullPlayerLyrics = Notification.Name("cassette.openFullPlayerLyrics")
    static let cassetteSelectAlbums = Notification.Name("cassette.selectAlbums")
    /// ⌘1…⌘0: раздел рейки, `userInfo["section"]` — `SidebarSection.rawValue`.
    static let cassetteSelectSection = Notification.Name("cassette.selectSection")
    /// ⌃⌘S: раскрыть или свернуть рейку.
    static let cassetteToggleRail = Notification.Name("cassette.toggleRail")
    static let cassetteNavigateToAlbum    = Notification.Name("cassetteNavigateToAlbum")
    static let cassetteNavigateToArtist   = Notification.Name("cassetteNavigateToArtist")
    static let cassetteNavigateToPlaylist = Notification.Name("cassetteNavigateToPlaylist")
    static let cassettePlaylistDeleted    = Notification.Name("cassette.playlistDeleted")
}
