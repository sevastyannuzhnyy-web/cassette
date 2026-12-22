// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftData
import SwiftSonic
import Testing
@testable import Cassette

/// Экраны глазами слушателя: Любимое без сети, правка плейлиста с ошибкой, отмена загрузки плейлиста,
/// плитка виджета.
@MainActor
@Suite("Экраны глазами слушателя")
struct ListenerScreensTests {

    // MARK: Любимое без сети

    private func makeFavorites(starred: [String], downloaded: [String]) throws -> FavoritesViewModel {
        let container = try AppContainer(inMemory: true)
        let config = ServerConfig(displayName: "S", baseURL: "http://127.0.0.1:9", username: "u", isActive: true)
        container.serverState.activeServer = ServerSnapshot(from: config)
        container.serverState.isOnline = false
        let context = container.modelContainer.mainContext
        for (i, id) in starred.enumerated() {
            context.insert(FavoriteRecord(itemType: .song, itemId: id,
                                          starredDate: Date(timeIntervalSince1970: Double(i)), serverId: config.id))
        }
        for id in downloaded {
            context.insert(DownloadedTrack(
                songId: id, serverId: config.id, albumId: nil, filePath: "\(id).mp3", fileSize: 1,
                mimeType: "audio/mpeg", title: id, artist: "A", album: nil, trackNumber: nil
            ))
        }
        try context.save()
        return FavoritesViewModel(
            libraryService: container.libraryService, downloadService: container.downloadService,
            toastService: container.toastService, serverState: container.serverState,
            modelContainer: container.modelContainer
        )
    }

    @Test("Любимое без сети: скачанные звёзды на экране, новые сверху, чужие загрузки не мешаются")
    func favoritesOfflineShowDownloaded() async throws {
        let vm = try makeFavorites(starred: ["old", "missing", "new"], downloaded: ["old", "new", "other"])
        await vm.load()
        #expect(vm.isOffline)
        #expect(vm.displaySongs.map(\.id) == ["new", "old"])
        #expect(!vm.isEmpty)
    }

    @Test("Любимое без сети: удалил скачанное, строка ушла")
    func favoritesOfflineRemoveDownload() async throws {
        let vm = try makeFavorites(starred: ["a", "b"], downloaded: ["a", "b"])
        await vm.load()
        await vm.removeDownload(id: "a")
        #expect(vm.displaySongs.map(\.id) == ["b"])
    }

    // MARK: Плейлисты

    @Test("правка плейлиста: ошибка сервера доходит до экрана, остальное не отправляется")
    func saveEditThrows() async {
        let service = PlaylistEditStub()
        service.renameError = URLError(.timedOut)
        await #expect(throws: URLError.self) {
            try await service.saveEdit(playlistId: "p", newName: "Новое", orderedSongIds: ["1"], comment: nil)
        }
        #expect(service.calls == ["rename"])
    }

    @Test("правка плейлиста: уходит только изменённое")
    func saveEditSendsChangesOnly() async throws {
        let service = PlaylistEditStub()
        try await service.saveEdit(playlistId: "p", newName: nil, orderedSongIds: ["1"], comment: nil)
        #expect(service.calls == ["reorder"])
    }

    @Test("«В плейлист»: список не пришёл, это ошибка, а не «плейлистов нет»")
    func addToPlaylistLoadFailure() async throws {
        let service = PlaylistEditStub()
        service.listError = URLError(.timedOut)
        let song = DisplayableSong(from: Song(id: "s", title: "S"))
        let vm = AddToPlaylistViewModel(song: song, playlistService: service, toastService: ToastService())
        await vm.load()
        #expect(vm.loadFailed)

        service.cached = [Playlist(id: "p", name: "P", songCount: 1, duration: 1)]
        await vm.load()
        #expect(vm.playlists.map(\.id) == ["p"], "без сети виден последний известный список")

        service.listError = nil
        await vm.load()
        #expect(!vm.loadFailed)
    }

    @Test("отмена загрузки плейлиста: оставшиеся песни не начинают качаться")
    func cancelPlaylistDownloadStopsTheRest() async throws {
        let server = StuckServer()
        let service = DownloadService(
            serverService: server, modelContainer: try ModelContainer.cassette(inMemory: true),
            toastService: ToastService(), cacheSettings: CacheSettings()
        )
        let songs = (1...8).map { Song(id: "s\($0)", title: "S\($0)") }
        let playlist = PlaylistWithSongs(id: "p", name: "P", songCount: 8, duration: 0, entry: songs)
        let download = Task { try? await service.download(playlist: playlist, serverId: UUID()) }
        await server.gate.arrived()

        await service.cancelPlaylistDownload("p")
        server.gate.open()
        server.isReleased = true
        await download.value

        #expect(server.asked <= BulkDownload.maxConcurrent)
        #expect(await !service.isDownloadingPlaylist("p"))
    }

    @Test("скачать, отменить и сразу снова скачать: вторая загрузка идёт и её можно отменить")
    func downloadAgainRightAfterCancel() async throws {
        let server = StuckServer()
        let service = DownloadService(
            serverService: server, modelContainer: try ModelContainer.cassette(inMemory: true),
            toastService: ToastService(), cacheSettings: CacheSettings()
        )
        let serverId = UUID()
        let album = AlbumID3(id: "al", name: "A", songCount: 1, duration: 1, song: [Song(id: "s", title: "S")])
        let first = Task { try? await service.download(album: album, serverId: serverId) }
        await server.gate.arrived()
        await service.cancelAlbumDownload("al")

        let second = Task { try? await service.download(album: album, serverId: serverId) }
        while server.asked < 2 { await Task.yield() }
        server.gate.open()
        await first.value

        #expect(await service.isDownloadingAlbum("al"))
        #expect(await service.isDownloading(songId: "s", serverId: serverId))
        await service.cancelAlbumDownload("al")
        server.isReleased = true
        await second.value
        #expect(await !service.isDownloadingAlbum("al"))
    }

    // MARK: Виджет

    @Test("плитка виджета: ссылка ведёт на свой альбом и переживает пробелы, «&» и кириллицу")
    func widgetLinkRoundTrip() throws {
        let item = SharedPinnedItem(id: "al/1", kind: .album, title: "Rock & Roll: Лучшее", subtitle: "КИНО", coverArtFilename: "al-1.jpg")
        let link = try #require(item.link)
        #expect(SharedPinnedItem(link: link) == item)
        #expect(MainTabView.destination(for: item)
                == .albumById(id: "al/1", name: "Rock & Roll: Лучшее", subtitle: "КИНО", coverArtId: "al-1", hasZoomSource: false))
        #expect(SharedPinnedItem(link: try #require(URL(string: "cassette://diagnostics/audio"))) == nil)
    }

    @Test("ссылка плитки ждёт, пока появятся вкладки, и отдаётся один раз")
    func widgetLinkWaitsForTabs() {
        let item = SharedPinnedItem(id: "p", kind: .playlist, title: "P", subtitle: nil, coverArtFilename: nil)
        // Свой центр: в приложении, где уже вошли, ссылку забрали бы его вкладки.
        WidgetLink.open(item, center: NotificationCenter())
        #expect(WidgetLink.take() == item)
        #expect(WidgetLink.take() == nil)
    }
}

@MainActor
private final class PlaylistEditStub: PlaylistServiceProtocol {
    var renameError: (any Error)?
    var listError: (any Error)?
    var cached: [Playlist]?
    private(set) var calls: [String] = []

    var cachedPlaylists: [Playlist]? { cached }
    func listPlaylists() async throws -> [Playlist] {
        if let listError { throw listError }
        return cached ?? []
    }
    func getPlaylist(id: String) async throws -> PlaylistWithSongs { throw URLError(.unknown) }
    @discardableResult
    func createPlaylist(name: String, description: String?) async throws -> PlaylistWithSongs { throw URLError(.unknown) }
    func renamePlaylist(id: String, newName: String) async throws {
        calls.append("rename")
        if let renameError { throw renameError }
    }
    func updateDescription(id: String, description: String) async throws { calls.append("comment") }
    func addTracks(playlistId: String, songs: [Song]) async throws {}
    func removeTracks(playlistId: String, indices: [Int]) async throws {}
    func reorderTracks(playlistId: String, orderedSongIds: [String]) async throws { calls.append("reorder") }
    func deletePlaylist(id: String, purgeDownloads: Bool) async throws {}
}

/// Первая загрузка стоит на входе, пока тест не отпустит; считает, сколько песен спросили сервер.
@MainActor
private final class StuckServer: ServerServiceProtocol {
    let state = ServerState()
    let gate = WaveGate()
    private(set) var asked = 0
    /// Отпускает и неотменённых: сломанная отмена должна падать, а не вешать прогон.
    var isReleased = false

    func activeCredentials() async throws -> ServerCredentials {
        asked += 1
        await gate.pass()
        // Остальные встают за первой: иначе очередь кончилась бы до отмены.
        while !Task.isCancelled, !isReleased { await Task.yield() }
        throw CancellationError()
    }
    func makeSwiftSonicClient() async throws -> SwiftSonicClient { throw CassetteError.notImplemented }
    func addServer(displayName: String, baseURL: String, username: String, password: String, customHeaders: [String: String]) async throws {}
    func removeServer(id: UUID) async throws {}
    func setActiveServer(id: UUID) async throws {}
    func updateCustomHeaders(_ headers: [String: String], forServer id: UUID) async throws {}
    func updateServer(id: UUID, displayName: String, baseURL: String, username: String, password: String, customHeaders: [String: String]) async throws {}
    func setMusicFolderScope(serverId: UUID, folderId: String?) async throws {}
    func setHiddenPlaylistKinds(serverId: UUID, kinds: Set<PlaylistKind>) async throws {}
    func setPlaylistKindHidden(serverId: UUID, kind: PlaylistKind, isHidden: Bool) async throws {}
    func setAudioMuseConfig(serverId: UUID, urlString: String?, token: String?) async throws {}
    func testConnection() async throws {}
    func testConnection(url: String, username: String, password: String, customHeaders: [String: String]) async throws {}
    func loadPersistedState() async {}
}
