import Foundation

// Типы Wave API (docs/wave-api.md). Оси карты и курса 0…1:
// x 0 = «Только моё», 1 = «Незнакомое»; y 0 = «Спокойнее», 1 = «Энергичнее».

struct WaveTrack: Codable, Hashable, Identifiable, Sendable {
    enum EnergySource: String, Codable, Sendable { case audiomuse, yandex }

    let id: String
    let title: String
    let artist: String
    let album: String
    let albumId: String
    let coverArt: String?
    let duration: Int
    let x: Double
    let y: Double
    let energySource: EnergySource
    let isNew: Bool
    let why: String
    /// Нужны «Итогам» и переходу к исполнителю; старый сервер их не отдаёт.
    var artistId: String? = nil
    var songGenre: String? = nil
}

/// Трек подборки «Что включить?» (GET /picks): трек волны, короткая причина и любимое ли.
struct WavePick: Codable, Hashable, Identifiable, Sendable {
    let track: WaveTrack
    /// «Любимое», «Из «Replay 2026»», «Давно не играло», «Редко звучит».
    let reason: String
    let loved: Bool
    var id: String { track.id }

    private enum CodingKeys: String, CodingKey { case reason, loved }

    init(track: WaveTrack, reason: String, loved: Bool) {
        self.track = track
        self.reason = reason
        self.loved = loved
    }

    init(from decoder: any Decoder) throws {
        track = try WaveTrack(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reason = try c.decode(String.self, forKey: .reason)
        loved = try c.decode(Bool.self, forKey: .loved)
    }

    func encode(to encoder: any Encoder) throws {
        try track.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(reason, forKey: .reason)
        try c.encode(loved, forKey: .loved)
    }
}

struct WavePicks: Codable, Hashable, Sendable {
    let picks: [WavePick]
}

/// Вайб библиотеки (GET /vibes): «Металл», «Пабный рок»… Вайб трека = вайб его исполнителя.
struct WaveVibe: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let count: Int
    /// Три главных исполнителя по любимому.
    let artists: [String]
    /// До 4 обложек разных исполнителей (Subsonic getCoverArt).
    let covers: [String]
}

struct WaveVibes: Codable, Hashable, Sendable {
    let vibes: [WaveVibe]
    let current: String?
}

/// Выбранный вайб в `State`: волна держится в нём до другого вайба, трека или «Как обычно».
struct WaveVibeRef: Codable, Hashable, Sendable {
    let id: String
    let title: String
}

struct WaveMapAlbum: Codable, Hashable, Identifiable, Sendable {
    var id: String { albumId }
    let albumId: String
    let coverArt: String?
    let artist: String
    let album: String
    let x: Double
    let y: Double
    let trackCount: Int
}

struct WaveBounds: Codable, Hashable, Sendable {
    let minX: Double
    let maxX: Double
    let minY: Double
    let maxY: Double
}

struct WaveMap: Codable, Hashable, Sendable {
    let albums: [WaveMapAlbum]
    let bounds: WaveBounds
}

struct WaveCourse: Codable, Hashable, Sendable {
    let x: Double
    let y: Double
    let label: String
}

struct WaveStep: Codable, Hashable, Sendable {
    enum Reaction: String, Codable, Sendable { case played, liked, skipped, disliked }

    let id: String
    let x: Double
    let y: Double
    let reaction: Reaction
}

/// Ручка волны, 0…1. flow: 0 = следующий как сейчас (похож по звуку, энергия плавно), 1 = разнообразно.
/// Доля нового отдельной ручки не имеет: её задаёт курс x («Только моё · Незнакомое»).
struct WaveTune: Codable, Hashable, Sendable {
    var flow: Double
}

struct WaveState: Codable, Hashable, Sendable {
    let course: WaveCourse
    let isDefault: Bool
    let queue: [WaveTrack]
    let history: [WaveStep]
    var answer: String?
    var answerTrackIds: [String]
    /// nil: сервер без ручек (до /tune), ползунков нет.
    var tune: WaveTune? = nil
    /// nil: без вайба (или сервер до /vibe).
    var vibe: WaveVibeRef? = nil
}

enum WaveNudge: String, Codable, Sendable { case up, down, left, right }

enum WaveEvent: String, Codable, Sendable {
    case started, finished, skipped, liked, unliked, disliked
    /// «Не в волну»: песня с двойниками или исполнитель больше не идут в волну, файл и звезда остаются.
    case hidden
    case artistHidden = "artist_hidden"
}

/// Что убрать из волны из меню «Не в волну».
enum WaveHideKind: Equatable, Sendable {
    case song, artist, artistWeek
}

/// Что снимает «Вернуть»: песня по id или исполнитель по имени (POST /unhide).
enum WaveHideTarget: Hashable, Sendable {
    case song(id: String)
    case artist(name: String)
}

/// GET /hidden: список «Не ставлю в волну».
struct WaveHiddenList: Codable, Hashable, Sendable {
    struct Artist: Codable, Hashable, Identifiable, Sendable {
        let name: String
        /// Unix-время конца; nil — навсегда.
        let until: TimeInterval?
        var id: String { name }
    }

    var songs: [WaveTrack]
    var artists: [Artist]

    var count: Int { songs.count + artists.count }

    func removing(_ target: WaveHideTarget) -> WaveHiddenList {
        var list = self
        switch target {
        case .song(let id): list.songs.removeAll { $0.id == id }
        case .artist(let name): list.artists.removeAll { $0.name == name }
        }
        return list
    }
}
