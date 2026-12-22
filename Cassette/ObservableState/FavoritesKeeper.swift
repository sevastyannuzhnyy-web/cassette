// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Observation
import OSLog
import SwiftData
import SwiftSonic

/// Что на телефоне уже скачано помимо Любимого. Отдельно от `DownloadServiceProtocol`, чтобы тесты подменяли его без SwiftData.
protocol FavoritesKeepLocalStore: Sendable {
    /// Песни скачанных альбомов и плейлистов: их файлы Любимое не удаляет никогда.
    func protectedSongIds(serverId: UUID) async -> Set<String>
    /// Скачанные песни с тем, по чему SameSong узнаёт одну песню под разными id.
    func downloadedSongs(ids: Set<String>, serverId: UUID) async -> [SameSong.Song]
}

/// «Держать Любимое в телефоне»: включено — всё Любимое тихо качается через `DownloadService`,
/// новый лайк докачивается сам. Что скачать и что убрать решает `FavoritesKeep.plan`; здесь сеть,
/// очередь и память между запусками.
@Observable
@MainActor
final class FavoritesKeeper {
    private(set) var isEnabled: Bool
    private(set) var status: FavoritesKeep.Status = .idle
    /// Песни Любимого по последнему удачному getStarred (переживает перезапуск, чтобы подпись была и офлайн).
    private(set) var starredCount = 0
    /// Из них уже в телефоне.
    private(set) var onDiskCount = 0
    /// Список Любимого хоть раз получен: до этого «0 песен» была бы неправдой.
    private(set) var knowsStarred = false
    /// Песни, скачанные ради Любимого. «Загрузки» не раскладывают их по альбомам.
    private(set) var ownedIds: Set<String> = []
    private(set) var syncTask: Task<Void, Never>?

    var remainingCount: Int { max(0, starredCount - onDiskCount) }

    /// Около скольких байт всё Любимое в выбранном формате загрузки.
    var estimatedBytes: Int64 {
        let format = cacheSettings.downloadFormat
        return entries.reduce(0) { $0 + FavoritesKeep.estimatedBytes(duration: $1.duration, size: $1.size, bitRate: $1.bitRate, format: format) }
    }

    @ObservationIgnored private var entries: [Entry] = []
    @ObservationIgnored private var loadedServerId: UUID?
    @ObservationIgnored private var rerunRequested = false
    @ObservationIgnored private var lastTrigger: Trigger?
    @ObservationIgnored private var likeObserver: Task<Void, Never>?
    @ObservationIgnored private var manualObserver: Task<Void, Never>?
    /// Песни, которые человек просил скачать сам за этот запуск: даже докачанные очередью, они не свои.
    @ObservationIgnored private var manualRequests: Set<String> = []
    /// Сервер, для которого размер до включения уже спрошен в этом запуске; звёзды сменились — спросить снова.
    @ObservationIgnored private var previewedServerId: UUID?

    private let fetchStarred: @Sendable () async throws -> [Song]
    private let downloads: any DownloadServiceProtocol
    private let local: any FavoritesKeepLocalStore
    private let serverState: ServerState
    private let cacheSettings: CacheSettings
    private let isAuthClosed: @Sendable () -> Bool
    private let freeSpace: @Sendable () -> Int64?
    private let defaults: UserDefaults

    init(
        fetchStarred: @escaping @Sendable () async throws -> [Song],
        downloads: any DownloadServiceProtocol,
        local: any FavoritesKeepLocalStore,
        serverState: ServerState,
        cacheSettings: CacheSettings,
        isAuthClosed: @escaping @Sendable () -> Bool = { AuthGate.shared.isClosed },
        freeSpace: @escaping @Sendable () -> Int64? = FavoritesKeeper.deviceFreeSpace,
        defaults: UserDefaults = .standard
    ) {
        self.fetchStarred = fetchStarred
        self.downloads = downloads
        self.local = local
        self.serverState = serverState
        self.cacheSettings = cacheSettings
        self.isAuthClosed = isAuthClosed
        self.freeSpace = freeSpace
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    // MARK: - Включение и выключение

    func enable() {
        guard !isEnabled else { return }
        isEnabled = true
        defaults.set(true, forKey: Self.enabledKey)
        requestSync()
    }

    /// Сколько песен уйдёт из телефона по «Удалить»: скачанное ради Любимого, кроме песен скачанных альбомов и плейлистов.
    func removableCount() async -> Int {
        guard let serverId = serverState.activeServer?.id else { return 0 }
        return await removable(serverId: serverId).count
    }

    /// Выключить. `removeFiles == false` («Оставить скачанными») ничего не удаляет: файлы становятся обычными загрузками.
    func disable(removeFiles: Bool) async {
        guard isEnabled else { return }
        isEnabled = false
        defaults.set(false, forKey: Self.enabledKey)
        syncTask?.cancel()
        await syncTask?.value
        status = .idle
        guard let serverId = serverState.activeServer?.id else { return }
        loadState(serverId: serverId)
        if removeFiles {
            for id in await removable(serverId: serverId) {
                do {
                    try await downloads.remove(songId: id, serverId: serverId)
                } catch {
                    Logger.download.error("Любимое: не удалось удалить '\(id, privacy: .public)': \(error.logText, privacy: .public)")
                }
            }
        }
        setOwned([], serverId: serverId)
        await refreshCounts()
    }

    // MARK: - Синхронизация

    /// Запустить докачку; идущая не прерывается, а повторяется после себя с новым списком.
    func requestSync() {
        guard isEnabled else { return }
        if syncTask != nil {
            rerunRequested = true
            return
        }
        syncTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                rerunRequested = false
                await runSync()
            } while rerunRequested && !Task.isCancelled && isEnabled
            syncTask = nil
        }
    }

    /// Счёт «N из M» по сохранённому списку и диску, без сети.
    func refreshCounts() async {
        guard let serverId = serverState.activeServer?.id else { return }
        loadState(serverId: serverId)
        let onDisk = await downloads.downloadedSongIds(serverId: serverId)
        ownedIds = ownedIds.intersection(onDisk)
        updateCounts(onDisk: onDisk)
    }

    /// Размер до включения: один лёгкий запрос списка звёзд, без загрузок и без записи в память между запусками.
    /// Офлайн или запрос не прошёл — подпись остаётся без цифр. Повторно только после смены звёзд или сервера.
    func previewIfNeeded() async {
        guard !isEnabled, serverState.isOnline, !isAuthClosed(), !serverState.credentialsRejected,
              let serverId = serverState.activeServer?.id, previewedServerId != serverId else { return }
        loadState(serverId: serverId)
        previewedServerId = serverId
        let songs: [Song]
        do {
            songs = try await fetchStarred()
        } catch {
            previewedServerId = nil
            return
        }
        guard !isEnabled, serverState.activeServer?.id == serverId else { return }
        setEntries(songs)
        updateCounts(onDisk: await downloads.downloadedSongIds(serverId: serverId))
    }

    /// Звёзды сменились: размер до включения устарел, при следующем показе спросить снова.
    func favoritesDidChange() {
        previewedServerId = nil
        requestSync()
    }

    /// Следить за лайками, сетью, паролем и сменой сервера: очередь ждёт и продолжает сама.
    func start() {
        observeTriggers()
        guard likeObserver == nil else { return }
        likeObserver = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .cassetteFavoriteDidChange) {
                self?.favoritesDidChange()
            }
        }
        manualObserver = Task { [weak self] in
            for await note in NotificationCenter.default.notifications(named: .cassetteSongDownloadRequested) {
                guard let songId = note.userInfo?["songId"] as? String,
                      let serverId = note.userInfo?["serverId"] as? UUID else { continue }
                self?.noteManualDownload(songId: songId, serverId: serverId)
            }
        }
    }

    /// Человек сам скачал песню (свайп, альбом, плейлист): файл больше не Любимого, звезда его не удалит.
    func noteManualDownload(songId: String, serverId: UUID) {
        guard serverId == serverState.activeServer?.id else { return }
        loadState(serverId: serverId)
        manualRequests.insert(songId)
        if ownedIds.contains(songId) {
            setOwned(ownedIds.subtracting([songId]), serverId: serverId)
        }
    }

    private func runSync() async {
        guard isEnabled, serverState.hasResolvedNetworkPath, let serverId = serverState.activeServer?.id else { return }
        loadState(serverId: serverId)
        guard canReachServer() else { return }

        status = .syncing
        let songs: [Song]
        do {
            songs = try await fetchStarred()
        } catch {
            Logger.download.info("Любимое: список не получен, ничего не трогаю: \(error.logText, privacy: .public)")
            status = isAuthClosed() || serverState.credentialsRejected ? .waitingForPassword : .waitingForNetwork
            return
        }
        guard !Task.isCancelled, isEnabled else { return }
        saveEntries(songs, serverId: serverId)

        var onDisk = await downloads.downloadedSongIds(serverId: serverId)
        setOwned(ownedIds.intersection(onDisk), serverId: serverId)
        var plan = await makePlan(.loaded(songs.map(\.sameSong)), onDisk: onDisk, serverId: serverId)
        updateCounts(onDisk: onDisk)

        let outcome = await downloadAll(plan.download, from: songs, serverId: serverId)
        guard !Task.isCancelled, isEnabled else { return }

        // Удаление только по свежему удачному списку: за время докачки звезду могли вернуть.
        onDisk = await downloads.downloadedSongIds(serverId: serverId)
        plan = await makePlan(.loaded(songs.map(\.sameSong)), onDisk: onDisk, serverId: serverId)
        if !plan.remove.isEmpty, canReachServer(), let fresh = try? await fetchStarred(), !Task.isCancelled, isEnabled {
            saveEntries(fresh, serverId: serverId)
            plan = await makePlan(.loaded(fresh.map(\.sameSong)), onDisk: onDisk, serverId: serverId)
            for id in plan.remove {
                // Пока строился план, песню могли скачать вручную.
                guard ownedIds.contains(id) else { continue }
                do {
                    try await downloads.remove(songId: id, serverId: serverId)
                    ownedIds.remove(id)
                } catch {
                    Logger.download.error("Любимое: не удалось убрать '\(id, privacy: .public)': \(error.logText, privacy: .public)")
                }
            }
            setOwned(ownedIds, serverId: serverId)
            onDisk = await downloads.downloadedSongIds(serverId: serverId)
        }
        updateCounts(onDisk: onDisk)
        if case .outOfSpace = outcome {
            status = .outOfSpace(fit: onDiskCount)
        } else {
            status = outcome
        }
    }

    /// Качает очередь по одной песне. Возвращает, чем кончилось: всё, ждёт сеть/пароль/Wi-Fi или нет места.
    private func downloadAll(_ ids: [String], from songs: [Song], serverId: UUID) async -> FavoritesKeep.Status {
        guard !ids.isEmpty else { return .idle }
        if serverState.isExpensive && !cacheSettings.cacheOverCellular { return .waitingForWiFi }
        let byId = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let format = cacheSettings.downloadFormat
        let sizes = ids.map { id in
            byId[id].map { FavoritesKeep.estimatedBytes(duration: $0.duration, size: $0.size, bitRate: $0.bitRate, format: format) } ?? 0
        }
        let fit = FavoritesKeep.affordableCount(sizes: sizes, freeBytes: freeSpace())

        var failed = 0
        for id in ids.prefix(fit) {
            guard !Task.isCancelled, isEnabled else { return .idle }
            guard canReachServer() else { return status }
            if serverState.isExpensive && !cacheSettings.cacheOverCellular { return .waitingForWiFi }
            guard let song = byId[id] else { continue }
            // Уже качается по чужой просьбе — файл не наш, удалять его потом нельзя.
            if await downloads.isDownloading(songId: id, serverId: serverId) { continue }
            do {
                try await downloads.downloadForFavorites(song: song, serverId: serverId)
            } catch {
                if isAuthClosed() || serverState.credentialsRejected { status = .waitingForPassword; return status }
                failed += 1
                continue
            }
            guard await downloads.isDownloaded(songId: id, serverId: serverId) else { failed += 1; continue }
            onDiskCount += 1
            guard !manualRequests.contains(id) else { continue }
            ownedIds.insert(id)
            setOwned(ownedIds, serverId: serverId)
        }
        if fit < ids.count { return .outOfSpace(fit: onDiskCount) }
        return failed > 0 ? .someFailed : .idle
    }

    private func canReachServer() -> Bool {
        if !serverState.isOnline {
            status = .waitingForNetwork
            return false
        }
        if isAuthClosed() || serverState.credentialsRejected {
            status = .waitingForPassword
            return false
        }
        return true
    }

    private func makePlan(_ starred: FavoritesKeep.Starred, onDisk: Set<String>, serverId: UUID) async -> FavoritesKeep.Plan {
        let owned = await local.downloadedSongs(ids: ownedIds.intersection(onDisk), serverId: serverId)
        let protected = await local.protectedSongIds(serverId: serverId)
        return FavoritesKeep.plan(starred: starred, onDisk: onDisk, owned: owned, protected: protected)
    }

    private func removable(serverId: UUID) async -> [String] {
        loadState(serverId: serverId)
        let onDisk = await downloads.downloadedSongIds(serverId: serverId)
        let protected = await local.protectedSongIds(serverId: serverId)
        return ownedIds.filter { onDisk.contains($0) && !protected.contains($0) }.sorted()
    }

    private func updateCounts(onDisk: Set<String>) {
        let ids = Set(entries.map(\.id))
        starredCount = ids.count
        onDiskCount = ids.intersection(onDisk).count
    }

    // MARK: - Триггеры

    private struct Trigger: Equatable {
        let serverId: UUID?
        let resolved: Bool
        let isOnline: Bool
        let isExpensive: Bool
        let cellularAllowed: Bool
        let credentialsRevision: Int
        let credentialsRejected: Bool
    }

    private func observeTriggers() {
        let trigger = withObservationTracking {
            Trigger(
                serverId: serverState.activeServer?.id,
                resolved: serverState.hasResolvedNetworkPath,
                isOnline: serverState.isOnline,
                isExpensive: serverState.isExpensive,
                cellularAllowed: cacheSettings.cacheOverCellular,
                credentialsRevision: serverState.credentialsRevision,
                credentialsRejected: serverState.credentialsRejected
            )
        } onChange: { [weak self] in
            // Срабатывает внутри записи, до нового значения: читать на следующем ходу.
            Task { @MainActor [weak self] in self?.observeTriggers() }
        }
        guard trigger != lastTrigger else { return }
        if trigger.serverId != lastTrigger?.serverId { loadedServerId = nil }
        lastTrigger = trigger
        Task { await refreshCounts() }
        requestSync()
    }

    // MARK: - Память между запусками

    private struct Entry: Codable {
        let id: String
        let duration: Int?
        let size: Int?
        let bitRate: Int?
    }

    private static let enabledKey = "cassette.favoritesKeep.enabled"
    private static func ownedKey(_ serverId: UUID) -> String { "cassette.favoritesKeep.owned.\(serverId.uuidString)" }
    private static func entriesKey(_ serverId: UUID) -> String { "cassette.favoritesKeep.starred.\(serverId.uuidString)" }

    private func loadState(serverId: UUID) {
        guard loadedServerId != serverId else { return }
        loadedServerId = serverId
        ownedIds = Set(defaults.stringArray(forKey: Self.ownedKey(serverId)) ?? [])
        let saved = defaults.data(forKey: Self.entriesKey(serverId))
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) }
        entries = saved ?? []
        knowsStarred = saved != nil
    }

    private func setOwned(_ ids: Set<String>, serverId: UUID) {
        ownedIds = ids
        defaults.set(ids.sorted(), forKey: Self.ownedKey(serverId))
    }

    private func setEntries(_ songs: [Song]) {
        var seen = Set<String>()
        entries = songs.filter { seen.insert($0.id).inserted }
            .map { Entry(id: $0.id, duration: $0.duration, size: $0.size, bitRate: $0.bitRate) }
        knowsStarred = true
    }

    private func saveEntries(_ songs: [Song], serverId: UUID) {
        setEntries(songs)
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.entriesKey(serverId))
    }

    nonisolated static func deviceFreeSpace() -> Int64? {
        let url = URL.documentsDirectory  // том, куда DownloadService кладёт файлы
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

extension Song {
    nonisolated var sameSong: SameSong.Song {
        SameSong.Song(id: id, artist: artist ?? "", title: title, duration: TimeInterval(duration ?? 0))
    }
}

// MARK: - SwiftData

/// Защищённые песни и метаданные из записей загрузок.
nonisolated struct SwiftDataFavoritesKeepStore: FavoritesKeepLocalStore {
    let modelContainer: ModelContainer

    func protectedSongIds(serverId: UUID) async -> Set<String> {
        await MainActor.run {
            let context = ModelContext(modelContainer)
            let sid = serverId
            let albums = (try? context.fetch(FetchDescriptor<DownloadedAlbum>(predicate: #Predicate { $0.serverId == sid }))) ?? []
            let playlists = (try? context.fetch(FetchDescriptor<DownloadedPlaylist>(predicate: #Predicate { $0.serverId == sid }))) ?? []
            let albumIds = Set(albums.map(\.albumId))
            let tracks = (try? context.fetch(FetchDescriptor<DownloadedTrack>(predicate: #Predicate { $0.serverId == sid }))) ?? []
            let inAlbums = tracks.filter { $0.albumId.map(albumIds.contains) ?? false }.map(\.songId)
            return Set(inAlbums).union(playlists.flatMap(\.songIds))
        }
    }

    func downloadedSongs(ids: Set<String>, serverId: UUID) async -> [SameSong.Song] {
        guard !ids.isEmpty else { return [] }
        return await MainActor.run {
            let context = ModelContext(modelContainer)
            let sid = serverId
            let tracks = (try? context.fetch(FetchDescriptor<DownloadedTrack>(predicate: #Predicate { $0.serverId == sid }))) ?? []
            return tracks.filter { ids.contains($0.songId) }.map {
                SameSong.Song(id: $0.songId, artist: $0.artist ?? "", title: $0.title, duration: TimeInterval($0.durationSeconds ?? 0))
            }
        }
    }
}
