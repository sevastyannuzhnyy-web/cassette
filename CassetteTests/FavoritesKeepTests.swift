// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
import Foundation
import SwiftData
import SwiftSonic
@testable import Cassette

private func song(_ id: String, _ artist: String = "Artist", _ title: String? = nil, duration: TimeInterval = 200) -> SameSong.Song {
    SameSong.Song(id: id, artist: artist, title: title ?? "Title \(id)", duration: duration)
}

// MARK: - План

/// Главное правило: файл, скачанный ради Любимого, уходит только по удачному списку и только если
/// песни в нём нет ни под старым id, ни под новым, который ещё не скачан.
@Suite("Favorites keep — sync plan")
struct FavoritesKeepPlanTests {

    @Test("getStarred не удался или нет сети: ничего не качать и ничего не удалять")
    func unavailableTouchesNothing() {
        let plan = FavoritesKeep.plan(
            starred: .unavailable,
            onDisk: ["a", "b"],
            owned: [song("a"), song("b")],
            protected: []
        )
        #expect(plan == FavoritesKeep.Plan())
    }

    @Test("недостающее Любимое качается по порядку списка, без повторов")
    func downloadsWhatIsMissing() {
        let plan = FavoritesKeep.plan(
            starred: .loaded([song("a"), song("b"), song("c"), song("b")]),
            onDisk: ["b"],
            owned: [],
            protected: []
        )
        #expect(plan.download == ["a", "c"])
        #expect(plan.remove.isEmpty)
    }

    @Test("снятая звезда: свой файл уходит")
    func unstarredOwnedIsRemoved() {
        let plan = FavoritesKeep.plan(
            starred: .loaded([song("a")]),
            onDisk: ["a", "gone"],
            owned: [song("a"), song("gone", "Other", "Other song")],
            protected: []
        )
        #expect(plan.remove == ["gone"])
    }

    @Test("снятая звезда у песни скачанного альбома или плейлиста: файл остаётся")
    func protectedIsNeverRemoved() {
        let plan = FavoritesKeep.plan(
            starred: .loaded([]),
            onDisk: ["inAlbum"],
            owned: [song("inAlbum")],
            protected: ["inAlbum"]
        )
        #expect(plan.remove.isEmpty)
    }

    @Test("чужой файл (скачан вручную) Любимое не удаляет, даже без звезды")
    func notOwnedIsNeverRemoved() {
        let plan = FavoritesKeep.plan(starred: .loaded([]), onDisk: ["manual"], owned: [], protected: [])
        #expect(plan.remove.isEmpty)
    }

    @Test("лайк из волны сменил id: сначала новый скачивается, старый остаётся")
    func idChangeKeepsOldUntilNewIsOnDisk() {
        let old = song("wave-1", "Кино", "Группа крови", duration: 285)
        let new = song("lib-1", "КИНО", "Группа крови", duration: 285)
        let plan = FavoritesKeep.plan(starred: .loaded([new]), onDisk: ["wave-1"], owned: [old], protected: [])
        #expect(plan.download == ["lib-1"])
        #expect(plan.remove.isEmpty)
    }

    @Test("новый id уже в телефоне: старый двойник уходит")
    func idChangeRemovesOldOnceNewIsOnDisk() {
        let old = song("wave-1", "Кино", "Группа крови", duration: 285)
        let new = song("lib-1", "КИНО", "Группа крови", duration: 285)
        let plan = FavoritesKeep.plan(starred: .loaded([new]), onDisk: ["wave-1", "lib-1"], owned: [old, new], protected: [])
        #expect(plan.download.isEmpty)
        #expect(plan.remove == ["wave-1"])
    }

    @Test("место: качается, пока остаётся резерв; неизвестное место не режет")
    func affordable() {
        let sizes: [Int64] = [100, 100, 100]
        #expect(FavoritesKeep.affordableCount(sizes: sizes, freeBytes: 1_250, reserve: 1_000) == 2)
        #expect(FavoritesKeep.affordableCount(sizes: sizes, freeBytes: 900, reserve: 1_000) == 0)
        #expect(FavoritesKeep.affordableCount(sizes: sizes, freeBytes: nil) == 3)
    }

    @Test("размер по формату загрузки")
    func estimate() {
        #expect(FavoritesKeep.estimatedBytes(duration: 200, size: 30_000_000, bitRate: 1_000, format: .original) == 30_000_000)
        #expect(FavoritesKeep.estimatedBytes(duration: 200, size: 30_000_000, bitRate: 1_000, format: .mp3_320) == 8_000_000)
        #expect(FavoritesKeep.estimatedBytes(duration: 200, size: nil, bitRate: 128, format: .mp3_320) == 3_200_000)
    }
}

// MARK: - Подписи

@Suite("Favorites keep — captions")
struct FavoritesKeepCaptionTests {
    private let nbsp = "\u{00A0}"

    /// Объём в формате Настроек и «Загрузок» (ByteCountFormatter, .file), пробел перед единицей неразрывный.
    private func settingsSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file).replacingOccurrences(of: " ", with: nbsp)
    }

    @Test("«412 песен, около 3,1 ГБ»: объём как в Настройках, с неразрывным пробелом")
    func caption() {
        #expect(FavoritesKeep.caption(songs: 412, bytes: 3_140_000_000) == "412 песен, около \(settingsSize(3_140_000_000))")
        #expect(FavoritesKeep.caption(songs: 1, bytes: 8_000_000) == "1 песня, около \(settingsSize(8_000_000))")
        #expect(FavoritesKeep.caption(songs: 22, bytes: 2_000_000_000) == "22 песни, около \(settingsSize(2_000_000_000))")
        #expect(FavoritesKeep.caption(songs: 0, bytes: 0) == "В Любимом пока нет песен")
        let size = FavoritesKeep.sizeText(3_140_000_000)
        #expect(size.contains(nbsp))
        #expect(!size.contains(" "))
        #expect(size.filter(\.isNumber) == "314", "два знака, как «3,14 ГБ» в Настройках")
    }

    @Test("подпись переключателя: размер, когда список известен, даже до включения; иначе без цифр")
    func toggleCaption() {
        #expect(FavoritesKeep.toggleCaption(knowsStarred: true, songs: 412, bytes: 3_140_000_000)
                == FavoritesKeep.caption(songs: 412, bytes: 3_140_000_000))
        #expect(FavoritesKeep.toggleCaption(knowsStarred: false, songs: 0, bytes: 0) == "Скачает всё Любимое и новые лайки")
    }

    @Test("строки докачки говорят реальные числа")
    func statusLines() {
        #expect(FavoritesKeep.progressLine(onDisk: 300, total: 412) == "Любимое · 300 из 412")
        #expect(FavoritesKeep.statusLine(.waitingForWiFi, remaining: 120, total: 412) == "Ждёт Wi-Fi · 120 песен")
        #expect(FavoritesKeep.statusLine(.outOfSpace(fit: 300), remaining: 112, total: 412) == "Хватило на 300 из 412")
        #expect(FavoritesKeep.statusLine(.idle, remaining: 0, total: 412) == nil)
        #expect(FavoritesKeep.removeQuestion(412) == "Удалить 412 песен из телефона?")
        #expect(FavoritesKeep.removeQuestion(1) == "Удалить 1 песню из телефона?")
    }
}

// MARK: - Исполнитель на моках

@MainActor
private final class FakeDownloads: DownloadServiceProtocol {
    var onDisk: Set<String> = []
    var downloaded: [String] = []
    var removed: [String] = []
    var failing: Set<String> = []

    nonisolated let progressStream: AsyncStream<[DownloadProgress]> = AsyncStream { $0.finish() }
    func downloadedURL(forSongId songId: String, serverId: UUID) async -> URL? { nil }
    func isDownloaded(songId: String, serverId: UUID) async -> Bool { onDisk.contains(songId) }
    func downloadedSongIds(serverId: UUID) async -> Set<String> { onDisk }
    func localCoverArtURL(forId coverArtId: String) async -> URL? { nil }
    func persistCover(_ data: Data, forId coverArtId: String) async {}
    func removeCover(forId coverArtId: String) async {}
    func clearStreamingCovers() async -> Int { 0 }
    func healMissingCovers(referencedIds: Set<String>) async -> Int { 0 }
    func garbageCollectOrphanedCovers(referencedIds: Set<String>) async -> Int { 0 }
    func localAlbumData(albumId: String, serverId: UUID) async -> LocalAlbumData? { nil }
    func localPlaylistData(playlistId: String, serverId: UUID) async -> LocalPlaylistData? { nil }
    func backfillPlaylistSongIds(playlistId: String, serverId: UUID, orderedSongIds: [String]) async {}
    func download(song: Song, serverId: UUID) async throws {
        if failing.contains(song.id) { throw URLError(.timedOut) }
        downloaded.append(song.id)
        onDisk.insert(song.id)
    }
    func download(album: AlbumID3, serverId: UUID) async throws {}
    func download(playlist: PlaylistWithSongs, serverId: UUID) async throws {}
    func remove(songId: String, serverId: UUID) async throws {
        removed.append(songId)
        onDisk.remove(songId)
    }
    func remove(albumId: String, serverId: UUID) async throws {}
    func remove(playlistId: String, serverId: UUID) async throws {}
    func cancelDownload(songId: String, serverId: UUID) async {}
    func cancelAlbumDownload(_ albumId: String) async {}
    func cancelPlaylistDownload(_ playlistId: String) async {}
    func isDownloading(songId: String, serverId: UUID) async -> Bool { false }
    func localArtistData(artistId: String, artistName: String?, serverId: UUID) async -> LocalArtistData? { nil }
    func isDownloadingAlbum(_ albumId: String) async -> Bool { false }
    func isDownloadingPlaylist(_ playlistId: String) async -> Bool { false }
}

private final class FakeLocal: FavoritesKeepLocalStore, @unchecked Sendable {
    var protected: Set<String> = []
    var songs: [String: SameSong.Song] = [:]
    func protectedSongIds(serverId: UUID) async -> Set<String> { protected }
    func downloadedSongs(ids: Set<String>, serverId: UUID) async -> [SameSong.Song] {
        ids.map { songs[$0] ?? song($0) }
    }
}

/// Список Любимого, который можно менять и ломать посреди теста.
private final class FakeStarred: @unchecked Sendable {
    var songs: [Song] = []
    var fails = false
    /// Номера вызовов (с 1), которые падают: например, повторный запрос перед удалением.
    var failingCalls: Set<Int> = []
    private(set) var calls = 0
    func fetch() throws -> [Song] {
        calls += 1
        if fails || failingCalls.contains(calls) { throw URLError(.notConnectedToInternet) }
        return songs
    }
}

@Suite("Favorites keep — keeper on mocks")
@MainActor
struct FavoritesKeeperTests {
    fileprivate let downloads = FakeDownloads()
    fileprivate let local = FakeLocal()
    fileprivate let starred = FakeStarred()
    let serverState = ServerState()
    /// Живые настройки хоста тестов: мобильную сеть тесты меняют только на время и возвращают.
    let settings = CacheSettings()
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: "FavoritesKeeperTests.\(UUID().uuidString)")!
        serverState.activeServer = ServerSnapshot(from: ServerConfig(displayName: "s", baseURL: "https://example.invalid", username: "u"))
        serverState.isOnline = true
        serverState.hasResolvedNetworkPath = true
    }

    private func makeKeeper(free: Int64? = nil, authClosed: Bool = false) -> FavoritesKeeper {
        let starred = starred
        return FavoritesKeeper(
            fetchStarred: { try starred.fetch() },
            downloads: downloads,
            local: local,
            serverState: serverState,
            cacheSettings: settings,
            isAuthClosed: { authClosed },
            freeSpace: { free },
            defaults: defaults
        )
    }

    private func sync(_ keeper: FavoritesKeeper) async {
        keeper.requestSync()
        await keeper.syncTask?.value
    }

    private func starredSongs(_ ids: String...) -> [Song] {
        ids.map { Song(id: $0, title: "Title \($0)", artist: "Artist", duration: 200, bitRate: 320) }
    }

    private var keepKeys: [String] {
        defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("cassette.favoritesKeep") }
    }

    @Test("до включения: один запрос списка даёт размер, ничего не качает и не пишет учёт")
    func previewBeforeEnabling() async {
        starred.songs = starredSongs("a", "b", "c")
        downloads.onDisk = ["b"]
        let keeper = makeKeeper()
        #expect(FavoritesKeep.toggleCaption(knowsStarred: keeper.knowsStarred, songs: keeper.starredCount, bytes: keeper.estimatedBytes)
                == "Скачает всё Любимое и новые лайки")

        await keeper.previewIfNeeded()
        #expect(starred.calls == 1)
        #expect(keeper.knowsStarred)
        #expect(keeper.starredCount == 3)
        #expect(keeper.estimatedBytes > 0)
        #expect(FavoritesKeep.toggleCaption(knowsStarred: keeper.knowsStarred, songs: keeper.starredCount, bytes: keeper.estimatedBytes)
                == FavoritesKeep.caption(songs: 3, bytes: keeper.estimatedBytes))
        #expect(!keeper.isEnabled)
        #expect(keeper.syncTask == nil)
        #expect(downloads.downloaded.isEmpty)
        #expect(downloads.removed.isEmpty)
        #expect(keeper.ownedIds.isEmpty)
        #expect(keepKeys.isEmpty)

        // Повторный показ раздела не спрашивает снова; смена звёзд — спрашивает.
        await keeper.previewIfNeeded()
        #expect(starred.calls == 1)
        keeper.favoritesDidChange()
        await keeper.previewIfNeeded()
        #expect(starred.calls == 2)
    }

    @Test("до включения офлайн или запрос упал: подпись без цифр, после ошибки спросит снова")
    func previewOfflineOrFailed() async {
        starred.songs = starredSongs("a")
        let keeper = makeKeeper()
        serverState.isOnline = false
        await keeper.previewIfNeeded()
        #expect(starred.calls == 0)
        #expect(!keeper.knowsStarred)

        serverState.isOnline = true
        starred.fails = true
        await keeper.previewIfNeeded()
        #expect(starred.calls == 1)
        #expect(!keeper.knowsStarred)

        starred.fails = false
        await keeper.previewIfNeeded()
        #expect(starred.calls == 2)
        #expect(keeper.starredCount == 1)
    }

    @Test("включено: предпросмотр не нужен, размер даёт синхронизация")
    func noPreviewWhenEnabled() async {
        starred.songs = starredSongs("a")
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        let calls = starred.calls
        await keeper.previewIfNeeded()
        #expect(starred.calls == calls)
    }

    @Test("включил: всё Любимое скачалось, счёт N из M настоящий")
    func enableDownloadsAll() async {
        starred.songs = starredSongs("a", "b", "c")
        downloads.onDisk = ["b"]
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        #expect(downloads.downloaded == ["a", "c"])
        #expect(keeper.starredCount == 3)
        #expect(keeper.onDiskCount == 3)
        #expect(keeper.ownedIds == ["a", "c"])
        #expect(keeper.status == .idle)
    }

    @Test("снял звезду: свой файл уходит при следующей синхронизации, чужой остаётся")
    func unstarRemovesOnlyOwned() async {
        starred.songs = starredSongs("a", "b")
        downloads.onDisk = ["b"]
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        starred.songs = []
        await sync(keeper)
        #expect(downloads.removed == ["a"])
        #expect(downloads.onDisk == ["b"])
    }

    @Test("getStarred упал: ничего не удаляется, хотя звезду сняли")
    func failedFetchRemovesNothing() async {
        starred.songs = starredSongs("a")
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        starred.songs = []
        // Падает только первый запрос синхронизации: повторный перед удалением прошёл бы, защищает именно первый.
        starred.failingCalls = [2]
        await sync(keeper)
        #expect(downloads.removed.isEmpty)
        #expect(downloads.onDisk == ["a"])
        #expect(keeper.status == .waitingForNetwork)
    }

    @Test("повторный getStarred перед удалением упал: ничего не удаляется")
    func failedSecondFetchRemovesNothing() async {
        starred.songs = starredSongs("a", "b")
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        #expect(starred.calls == 1)

        starred.songs = starredSongs("b")
        starred.failingCalls = [3]  // 2 — список синхронизации, 3 — свежий список перед удалением
        await sync(keeper)
        #expect(starred.calls == 3)
        #expect(downloads.removed.isEmpty)
        #expect(downloads.onDisk == ["a", "b"])

        await sync(keeper)
        #expect(downloads.removed == ["a"])
    }

    @Test("Сева сам скачал песню, которую держало Любимое: снятая звезда её не удаляет")
    func manualDownloadIsNoLongerOwned() async {
        starred.songs = starredSongs("a", "b")
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        #expect(keeper.ownedIds == ["a", "b"])

        keeper.noteManualDownload(songId: "a", serverId: serverState.activeServer!.id)
        #expect(keeper.ownedIds == ["b"])
        starred.songs = []
        await sync(keeper)
        #expect(downloads.removed == ["b"])
        #expect(downloads.onDisk == ["a"])

        // И после перезапуска «a» не своя.
        #expect(await makeKeeper().removableCount() == 0)
    }

    @Test("попросил песню вручную, а докачала очередь Любимого: файл всё равно не свой")
    func manualRequestWinsOverQueue() async {
        starred.songs = starredSongs("a")
        let keeper = makeKeeper()
        keeper.noteManualDownload(songId: "a", serverId: serverState.activeServer!.id)
        keeper.enable()
        await keeper.syncTask?.value
        #expect(downloads.downloaded == ["a"])
        #expect(keeper.ownedIds.isEmpty)
        starred.songs = []
        await sync(keeper)
        #expect(downloads.removed.isEmpty)
    }

    @Test("офлайн: не спрашивает список, ничего не удаляет, ждёт сеть и продолжает сама")
    func offlineWaitsThenResumes() async {
        starred.songs = starredSongs("a", "b")
        let keeper = makeKeeper()
        serverState.isOnline = false
        keeper.enable()
        await keeper.syncTask?.value
        #expect(downloads.downloaded.isEmpty)
        #expect(keeper.status == .waitingForNetwork)

        serverState.isOnline = true
        await sync(keeper)
        #expect(downloads.downloaded == ["a", "b"])
    }

    @Test("отвергнутый пароль: очередь ждёт пароль")
    func rejectedPasswordWaits() async {
        starred.songs = starredSongs("a")
        let keeper = makeKeeper(authClosed: true)
        keeper.enable()
        await keeper.syncTask?.value
        #expect(downloads.downloaded.isEmpty)
        #expect(keeper.status == .waitingForPassword)
    }

    @Test("нет Wi-Fi и мобильная сеть выключена: «Ждёт Wi-Fi · K песен»")
    func cellularWaitsForWiFi() async {
        starred.songs = starredSongs("a", "b", "c")
        downloads.onDisk = ["a"]
        serverState.isExpensive = true
        let original = settings.cacheOverCellular
        settings.cacheOverCellular = false
        defer { settings.cacheOverCellular = original }
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        #expect(downloads.downloaded.isEmpty)
        #expect(keeper.status == .waitingForWiFi)
        #expect(FavoritesKeep.statusLine(keeper.status, remaining: keeper.remainingCount, total: keeper.starredCount) == "Ждёт Wi-Fi · 2 песни")
    }

    @Test("мобильная сеть разрешена: качает и без Wi-Fi")
    func cellularAllowedDownloads() async {
        starred.songs = starredSongs("a")
        serverState.isExpensive = true
        let original = settings.cacheOverCellular
        settings.cacheOverCellular = true
        defer { settings.cacheOverCellular = original }
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        #expect(downloads.downloaded == ["a"])
    }

    @Test("мало места: качает до резерва и пишет «Хватило на N из M»")
    func lowSpaceStopsAtReserve() async {
        starred.songs = starredSongs("a", "b", "c", "d")
        // Места на две с половиной песни сверх резерва, в каком бы формате ни качалось.
        let perSong = FavoritesKeep.estimatedBytes(duration: 200, size: nil, bitRate: 320, format: settings.downloadFormat)
        let keeper = makeKeeper(free: FavoritesKeep.reserveBytes + perSong * 5 / 2)
        keeper.enable()
        await keeper.syncTask?.value
        #expect(downloads.downloaded == ["a", "b"])
        #expect(keeper.status == .outOfSpace(fit: 2))
        #expect(FavoritesKeep.statusLine(keeper.status, remaining: keeper.remainingCount, total: keeper.starredCount) == "Хватило на 2 из 4")
    }

    @Test("перезапуск: включённость и свои файлы помнятся, снятая звезда после перезапуска убирает свой файл")
    func survivesRestart() async {
        starred.songs = starredSongs("a", "b")
        let first = makeKeeper()
        first.enable()
        await first.syncTask?.value

        let second = makeKeeper()
        #expect(second.isEnabled)
        await second.refreshCounts()
        #expect(second.starredCount == 2)
        #expect(second.ownedIds == ["a", "b"])

        starred.songs = starredSongs("b")
        await sync(second)
        #expect(downloads.removed == ["a"])
    }

    @Test("выключил и «Оставить скачанными»: ничего не удалено, файлы больше не свои")
    func turnOffKeepingFiles() async {
        starred.songs = starredSongs("a", "b")
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        #expect(await keeper.removableCount() == 2)

        await keeper.disable(removeFiles: false)
        #expect(downloads.removed.isEmpty)
        #expect(downloads.onDisk == ["a", "b"])
        #expect(!keeper.isEnabled)
        #expect(keeper.ownedIds.isEmpty)
    }

    @Test("выключил и «Удалить»: уходят свои файлы, кроме песен скачанных альбомов")
    func turnOffRemovingFiles() async {
        starred.songs = starredSongs("a", "b")
        downloads.onDisk = ["manual"]
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        local.protected = ["b"]
        #expect(await keeper.removableCount() == 1)

        await keeper.disable(removeFiles: true)
        #expect(downloads.removed == ["a"])
        #expect(downloads.onDisk == ["b", "manual"])
    }

    @Test("смена id после лайка из волны: новый скачан раньше, чем убран старый")
    func idChangeDownloadsBeforeRemoving() async {
        starred.songs = [Song(id: "wave-1", title: "Группа крови", artist: "Кино", duration: 285)]
        let keeper = makeKeeper()
        keeper.enable()
        await keeper.syncTask?.value
        local.songs["wave-1"] = SameSong.Song(id: "wave-1", artist: "Кино", title: "Группа крови", duration: 285)

        starred.songs = [Song(id: "lib-1", title: "Группа крови", artist: "КИНО", duration: 285)]
        downloads.failing = ["lib-1"]
        await sync(keeper)
        #expect(downloads.removed.isEmpty, "новый не скачался — старый остаётся")

        downloads.failing = []
        await sync(keeper)
        #expect(downloads.downloaded == ["wave-1", "lib-1"])
        #expect(downloads.removed == ["wave-1"])
    }
}

// MARK: - Проводка: ручная загрузка и весь список Любимого

/// Записывает адреса запросов и отвечает одной песней в Любимом.
private final class StarredRecordingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    var requested: [URL] { lock.withLock { urls } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(string: "https://stub.example.com")!
        lock.withLock { urls.append(url) }
        let body = Data(#"{"subsonic-response":{"status":"ok","version":"1.16.1","starred2":{"song":[{"id":"s1","title":"T"}]}}}"#.utf8)
        return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

/// Песни, о ручной загрузке которых объявил DownloadService (объявление приходит с его потока).
private final class AnnouncedSongs: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String] = []
    var all: [String] { lock.withLock { ids } }
    func append(_ id: String) { lock.withLock { ids.append(id) } }
}

@MainActor
private final class ScopedServerService: ServerServiceProtocol {
    let state = ServerState()
    let transport = StarredRecordingTransport()

    init(musicFolderId: String) {
        state.activeServer = ServerSnapshot(from: ServerConfig(
            displayName: "s", baseURL: "https://stub.example.com", username: "u", selectedMusicFolderId: musicFolderId
        ))
    }

    func makeSwiftSonicClient() async throws -> SwiftSonicClient {
        SwiftSonicClient(
            configuration: ServerConfiguration(serverURL: URL(string: "https://stub.example.com")!, username: "u", password: "p"),
            transport: transport,
            retryPolicy: .none
        )
    }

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
    func activeCredentials() async throws -> ServerCredentials { throw CassetteError.notImplemented }
    func loadPersistedState() async {}
}

@Suite("Favorites keep — wiring")
@MainActor
struct FavoritesKeepWiringTests {

    @Test("выбрана одна медиатека: Любимое для телефона берётся из всех, урезанный список ничего не удалит")
    func starredIgnoresLibraryScope() async throws {
        let server = ScopedServerService(musicFolderId: "lib-2")
        let container = try ModelContainer.cassette(inMemory: true)
        let library = LibraryService(
            serverService: server, modelContainer: container,
            downloadService: FakeDownloads(), statsService: StatsService(modelContainer: container)
        )
        // Обычный экран Любимого урезан медиатекой — так и задумано.
        _ = try await library.getStarred2()
        let scoped = try #require(server.transport.requested.last)
        #expect(scoped.path.hasSuffix("getStarred2") || scoped.path.hasSuffix("getStarred2.view"))
        #expect(scoped.query?.contains("musicFolderId=lib-2") == true)

        let songs = try await library.allStarredSongs()
        #expect(songs.map(\.id) == ["s1"])
        #expect(server.transport.requested.count == 2)
        let all = try #require(server.transport.requested.last)
        #expect(all.path == scoped.path)
        #expect(all.query?.contains("musicFolderId") != true)
    }

    @Test("ручная загрузка объявляет себя, загрузка Любимого — нет")
    func manualDownloadIsAnnounced() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("FavoritesKeepWiring-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let service = DownloadService(
            serverService: MockServerService(),
            modelContainer: try ModelContainer.cassette(inMemory: true),
            toastService: ToastService(),
            cacheSettings: CacheSettings(),
            baseDirectory: base
        )
        let serverId = UUID()
        let announced = AnnouncedSongs()
        // Пост синхронный, на потоке DownloadService: к возврату из download он уже записан.
        let token = NotificationCenter.default.addObserver(forName: .cassetteSongDownloadRequested, object: nil, queue: nil) { note in
            guard note.userInfo?["serverId"] as? UUID == serverId, let id = note.userInfo?["songId"] as? String else { return }
            announced.append(id)
        }
        defer { NotificationCenter.default.removeObserver(token) }

        // Сервера нет, загрузки падают; важно только объявление, и оно до попытки.
        try? await service.download(song: Song(id: "manual", title: "M"), serverId: serverId)
        try? await service.downloadForFavorites(song: Song(id: "kept", title: "K"), serverId: serverId)
        #expect(announced.all == ["manual"])
    }
}
