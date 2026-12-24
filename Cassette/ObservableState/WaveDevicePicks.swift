import Foundation
import SwiftData

/// Почему «Что включить?» собрано в приложении, а не пришло с сервера волны.
nonisolated enum WavePicksFallback: Equatable, Sendable {
    /// Волны на сервере нет: подборка из его медиатеки.
    case library
    /// /picks не ответил: нет сети, сервер лежит или не настроен.
    case unreachable
    /// Сервер не принял пароль.
    case authFailed

    /// Почему курс сейчас не задать. Подборка с сервера остаётся на экране и без сети, курс без неё не работает.
    static func steering(picks: WavePicksFallback?, isOnline: Bool) -> WavePicksFallback? {
        picks ?? (isOnline ? nil : .unreachable)
    }
}

/// Песня для подборки без волны: скачана, лежит в кэше прослушанного или пришла из медиатеки сервера.
nonisolated struct WaveDeviceSong: Equatable, Sendable {
    let song: DisplayableSong
    let loved: Bool
    /// В «Загрузках»; иначе в кэше прослушанного.
    let downloaded: Bool
    /// Случайная песня медиатеки: причины у неё нет.
    var random = false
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
            rest.filter { !$0.loved && !$0.downloaded && !$0.random },
        ].map { $0.shuffled(using: &rng) }
        if rest.contains(where: \.random) {
            buckets.append(rest.filter { !$0.loved && !$0.downloaded && $0.random }.shuffled(using: &rng))
        }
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

    /// Тапнутая песня, за ней песни `shown` по кругу с неё, потом остальное вперемешку.
    static func queue(startingWith start: DisplayableSong, then shown: [String] = [], from songs: [DisplayableSong],
                      using rng: inout some RandomNumberGenerator) -> [DisplayableSong] {
        let byId = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let index = shown.firstIndex(of: start.id) ?? 0
        let next = (shown[index...] + shown[..<index]).filter { $0 != start.id }.compactMap { byId[$0] }
        let taken = Set(next.map(\.id) + [start.id])
        return Array(([start] + next + songs.filter { !taken.contains($0.id) }.shuffled(using: &rng)).prefix(queueLimit))
    }

    private static func pick(_ song: WaveDeviceSong) -> WavePick {
        let reason = song.loved ? lovedReason : song.downloaded ? downloadedReason
            : song.random ? "" : recentReason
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

    // MARK: - Что в медиатеке сервера

    /// Любимое, недавно игравшее и случайное. Случайное обязано прийти: по нему видно, что сервер отвечает.
    static func library(starred: [DisplayableSong], recent: [PlaybackEventDTO], random: [DisplayableSong]) -> [WaveDeviceSong] {
        var seen = Set<String>()
        return starred.filter { seen.insert($0.id).inserted }.map { WaveDeviceSong(song: $0, loved: true, downloaded: false) }
            + recent.filter { seen.insert($0.trackId).inserted }
                .map { WaveDeviceSong(song: song(from: $0), loved: false, downloaded: false) }
            + random.filter { seen.insert($0.id).inserted }
                .map { WaveDeviceSong(song: $0, loved: false, downloaded: false, random: true) }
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
    static func notice(_ fallback: WavePicksFallback, isOnline: Bool) -> String {
        switch fallback {
        case .library: ""
        case .authFailed: "Пароль от сервера сменился"
        case .unreachable: isOnline ? "Без сервера" : "Без сети"
        }
    }

    /// Для VoiceOver на «Скажи словами» и «Точнее»: курс задаёт сервер.
    static func steer(_ fallback: WavePicksFallback, isOnline: Bool) -> String {
        switch fallback {
        case .library: ""
        case .authFailed: "Курс получится задать после нового пароля"
        case .unreachable: isOnline ? "Курс получится задать, когда сервер ответит"
                                    : "Курс получится задать, когда появится сеть"
        }
    }
}
