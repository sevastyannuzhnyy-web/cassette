import Foundation
import SwiftData

/// Почему «Что включить?» собрано в телефоне, а не пришло с сервера волны.
nonisolated enum WavePicksFallback: Equatable, Sendable {
    /// /picks не ответил: нет сети, сервер лежит или не настроен.
    case unreachable
    /// Сервер не принял пароль.
    case authFailed
}

/// Песня, которая играет без сервера: скачана или лежит в кэше прослушанного.
nonisolated struct WaveDeviceSong: Equatable, Sendable {
    let song: DisplayableSong
    let loved: Bool
    /// В «Загрузках»; иначе в кэше прослушанного.
    let downloaded: Bool
}

/// «Что включить?» без сервера волны: подборка из того, что в телефоне.
enum WaveDevicePicks {
    static let limit = 20
    /// Очередь после тапа: больше плееру не нужно, дальше играет и так час с лишним.
    static let queueLimit = 200
    static let lovedReason = "Любимое"
    static let downloadedReason = "Скачано"
    static let recentReason = "Недавно играло"

    /// До `limit` строк, по одной песне на исполнителя. Сначала песни последней подборки сервера
    /// (`preferred`, в её порядке), что есть в телефоне: это вайб под час, как его подобрал сервер.
    /// Дальше любимое, скачанное и недавно игравшее по кругу в случайном порядке, чтобы любимое шло
    /// вперемешку с остальным, а не стопкой сверху.
    static func picks(from songs: [WaveDeviceSong], preferring preferred: [String] = [], limit: Int = limit,
                      using rng: inout some RandomNumberGenerator) -> [WavePick] {
        let byId = Dictionary(songs.map { ($0.song.id, $0) }, uniquingKeysWith: { first, _ in first })
        var artists = Set<String>()
        var result: [WavePick] = []
        for song in preferred.compactMap({ byId[$0] }) where result.count < limit {
            guard artists.insert(artistKey(song.song)).inserted else { continue }
            result.append(pick(song))
        }
        let taken = Set(result.map(\.id))
        let rest = songs.filter { !taken.contains($0.song.id) }
        var buckets = [
            rest.filter(\.loved),
            rest.filter { !$0.loved && $0.downloaded },
            rest.filter { !$0.loved && !$0.downloaded },
        ].map { $0.shuffled(using: &rng) }
        while result.count < limit, buckets.contains(where: { !$0.isEmpty }) {
            for index in buckets.indices.shuffled(using: &rng) where result.count < limit {
                while let next = buckets[index].popLast() {
                    guard artists.insert(artistKey(next.song)).inserted else { continue }
                    result.append(pick(next))
                    break
                }
            }
        }
        return result
    }

    /// Тапнутая песня, за ней остальное из телефона вперемешку.
    static func queue(startingWith start: DisplayableSong, from songs: [DisplayableSong],
                      using rng: inout some RandomNumberGenerator) -> [DisplayableSong] {
        [start] + songs.filter { $0.id != start.id }.shuffled(using: &rng).prefix(queueLimit - 1)
    }

    private static func pick(_ song: WaveDeviceSong) -> WavePick {
        let reason = song.loved ? lovedReason : song.downloaded ? downloadedReason : recentReason
        return WavePick(track: WaveTrack(song: song.song), reason: reason, loved: song.loved)
    }

    /// Первый из исполнителей через запятую; без исполнителя песня сама себе исполнитель.
    private static func artistKey(_ song: DisplayableSong) -> String {
        let first = (song.artist ?? "").components(separatedBy: ", ").first ?? ""
        let key = first.trimmingCharacters(in: .whitespaces).lowercased()
        return key.isEmpty ? "id:\(song.id)" : key
    }

    // MARK: - Что в телефоне

    /// Скачанное этого сервера и недавно игравшее, чей файл ещё в кэше; звёзды из локальной копии.
    /// Без сети: всё читается с диска.
    static func load(modelContainer: ModelContainer, serverId: UUID, stats: StatsService,
                     cache: any AudioStreamCacheProtocol, recentLimit: Int = 300) async -> [WaveDeviceSong] {
        let context = ModelContext(modelContainer)
        let songType = FavoriteType.song.rawValue
        let lovedIds = Set(((try? context.fetch(FetchDescriptor<FavoriteRecord>(
            predicate: #Predicate { $0.itemType == songType && $0.serverId == serverId }
        ))) ?? []).map(\.itemId))
        let downloaded = ((try? context.fetch(FetchDescriptor<DownloadedTrack>(
            predicate: #Predicate { $0.serverId == serverId }
        ))) ?? []).map { DisplayableSong(from: $0) }

        var seen = Set(downloaded.map(\.id))
        var result = downloaded.map { WaveDeviceSong(song: $0, loved: lovedIds.contains($0.id), downloaded: true) }
        for event in await stats.recentEvents(limit: recentLimit, serverId: serverId.uuidString) {
            guard seen.insert(event.trackId).inserted,
                  await cache.cachedURL(forSongId: event.trackId, serverId: serverId) != nil else { continue }
            result.append(WaveDeviceSong(song: song(from: event), loved: lovedIds.contains(event.trackId), downloaded: false))
        }
        return result
    }

    private static func song(from event: PlaybackEventDTO) -> DisplayableSong {
        DisplayableSong(id: event.trackId, title: event.trackTitle, artist: event.artistName, albumId: event.albumId,
                        albumName: event.albumTitle, artistId: event.artistId, genre: event.genre,
                        duration: event.trackDuration, trackNumber: nil, isDownloaded: false, coverArtId: nil,
                        audioFormat: nil, replayGainTrackGain: nil, replayGainTrackPeak: nil,
                        replayGainAlbumGain: nil, replayGainAlbumPeak: nil, replayGainBaseGain: nil,
                        replayGainFallbackGain: nil)
    }
}

/// Подписи подборки из телефона. Нет сети и сервер не отвечает пишутся по-разному.
nonisolated enum WaveDevicePicksText {
    static func subtitle(_ fallback: WavePicksFallback, isOnline: Bool) -> String {
        "\(lead(fallback, isOnline: isOnline)) · из того, что в телефоне"
    }

    static func empty(_ fallback: WavePicksFallback, isOnline: Bool) -> String {
        let lead = switch fallback {
        case .authFailed: "Пароль от сервера сменился, а скачанного нет"
        case .unreachable: "\(self.lead(fallback, isOnline: isOnline)) и без скачанного"
        }
        return "\(lead). Включи «Держать Любимое в телефоне»"
    }

    /// Под «Скажи словами» и «Точнее»: курс задаёт сервер.
    static func steer(_ fallback: WavePicksFallback, isOnline: Bool) -> String {
        switch fallback {
        case .authFailed: "Курс получится задать после нового пароля"
        case .unreachable: isOnline ? "Курс получится задать, когда сервер ответит"
                                    : "Курс получится задать, когда появится сеть"
        }
    }

    private static func lead(_ fallback: WavePicksFallback, isOnline: Bool) -> String {
        switch fallback {
        case .authFailed: "Пароль от сервера сменился"
        case .unreachable: isOnline ? "Без сервера" : "Без сети"
        }
    }
}
