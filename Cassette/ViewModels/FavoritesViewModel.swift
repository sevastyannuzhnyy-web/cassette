// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import OSLog
import SwiftData
import SwiftSonic

@Observable
@MainActor
final class FavoritesViewModel {
    var songs: [Song] = []
    var albums: [AlbumID3] = []
    var artists: [ArtistID3] = []
    /// Скачанное Любимое с диска: показывается, пока сервер недоступен.
    private(set) var offlineSongs: [DisplayableSong] = []
    private(set) var isOffline = false
    var displaySongs: [DisplayableSong] { isOffline ? offlineSongs : songs.map { DisplayableSong(from: $0) } }
    var isEmpty: Bool { displaySongs.isEmpty && (isOffline || (albums.isEmpty && artists.isEmpty)) }
    var isLoading = false
    var error: UserFacingError?
    /// How many favorite songs are still missing locally — drives the download-all button's
    /// enabled state. Refreshed after a load, after a batch, and again on tap.
    private(set) var pendingDownloadCount = 0
    /// True while a download-all batch is queueing.
    private(set) var isDownloadingAll = false
    /// Song ids whose own download is in flight, driving the per-row spinner. A bulk batch does
    /// not populate this: there, rows flip as each file lands, through the list's `@Query` — the
    /// same behaviour the album and playlist lists have.
    private(set) var downloadingIds: Set<String> = []

    private let libraryService: any LibraryServiceProtocol
    private let downloadService: any DownloadServiceProtocol
    private let toastService: ToastService
    private let serverState: ServerState
    private let modelContainer: ModelContainer

    init(
        libraryService: any LibraryServiceProtocol,
        downloadService: any DownloadServiceProtocol,
        toastService: ToastService,
        serverState: ServerState,
        modelContainer: ModelContainer
    ) {
        self.libraryService = libraryService
        self.downloadService = downloadService
        self.toastService = toastService
        self.serverState = serverState
        self.modelContainer = modelContainer
    }

    func load() async {
        isLoading = true
        error = nil
        do {
            let starred = try await libraryService.getStarred2()
            songs = starred.song ?? []
            albums = starred.album ?? []
            artists = starred.artist ?? []
            isOffline = false
        } catch {
            self.error = UserFacingError.from(error)
            // Сбой при живой сети и уже показанном списке: список остаётся как был.
            if !serverState.isOnline || isEmpty {
                offlineSongs = downloadedFavorites()
                isOffline = true
            }
        }
        isLoading = false
        await refreshPendingDownloadCount()
    }

    /// Звёзды из локальной копии, чьи файлы лежат в телефоне; недавно отмеченные сверху.
    private func downloadedFavorites() -> [DisplayableSong] {
        guard let serverId = serverState.activeServer?.id else { return [] }
        let context = ModelContext(modelContainer)
        let songType = FavoriteType.song.rawValue
        let stars = (try? context.fetch(FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.itemType == songType && $0.serverId == serverId },
            sortBy: [SortDescriptor(\.starredDate, order: .reverse)]
        ))) ?? []
        let tracks = (try? context.fetch(FetchDescriptor<DownloadedTrack>(
            predicate: #Predicate { $0.serverId == serverId }
        ))) ?? []
        let byId = Dictionary(tracks.map { ($0.songId, $0) }, uniquingKeysWith: { first, _ in first })
        return stars.compactMap { byId[$0.itemId].map { DisplayableSong(from: $0) } }
    }

    // MARK: - Download all

    /// Recomputes how many favorite songs are still missing locally and returns it. Called on tap
    /// as well as after a load, so a confirmation prompt quotes a live number.
    @discardableResult
    func refreshPendingDownloadCount() async -> Int {
        pendingDownloadCount = await pendingDownloads().count
        return pendingDownloadCount
    }

    /// Queues every not-yet-downloaded favorite song through the shared download pipeline.
    func downloadAll() async {
        guard !isDownloadingAll, let serverId = serverState.activeServer?.id else { return }
        let missing = await pendingDownloads()
        guard !missing.isEmpty else { return }
        isDownloadingAll = true
        defer { isDownloadingAll = false }
        toastService.show(String(localized: "Downloading \(missing.count) tracks"))
        Logger.download.info("Favorites: queueing \(missing.count, privacy: .public) tracks for download")
        await BulkDownload.run(missing, serverId: serverId, using: downloadService)
        await refreshPendingDownloadCount()
    }

    /// Downloads one favorite track, mirroring the album and playlist detail views' row action.
    func downloadSong(id: String) async {
        guard let song = songs.first(where: { $0.id == id }),
              let serverId = serverState.activeServer?.id else { return }
        downloadingIds.insert(id)
        defer { downloadingIds.remove(id) }
        do {
            try await downloadService.download(song: song, serverId: serverId)
        } catch {
            Logger.download.error("Favorites: download of '\(id, privacy: .public)' failed: \(error.logText, privacy: .public)")
            toastService.showError(String(localized: "Download failed"))
        }
        await refreshPendingDownloadCount()
    }

    /// Removes one downloaded track, so the row's context menu matches the detail views'.
    func removeDownload(id: String) async {
        guard let serverId = serverState.activeServer?.id else { return }
        do {
            try await downloadService.remove(songId: id, serverId: serverId)
        } catch {
            Logger.download.error("Favorites: removing download of '\(id, privacy: .public)' failed: \(error.logText, privacy: .public)")
        }
        if isOffline { offlineSongs = downloadedFavorites() }
        await refreshPendingDownloadCount()
    }

    /// Starred SONGS only, minus what is on disk. Tracks belonging to favorited albums or artists
    /// are deliberately excluded — the button in this view means "my starred songs".
    private func pendingDownloads() async -> [Song] {
        guard let serverId = serverState.activeServer?.id else { return [] }
        let downloadedIds = await downloadService.downloadedSongIds(serverId: serverId)
        return BulkDownload.missing(from: songs, downloadedIds: downloadedIds)
    }
}
