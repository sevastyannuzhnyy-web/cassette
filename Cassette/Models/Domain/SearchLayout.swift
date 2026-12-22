import Foundation
import SwiftSonic

/// Раскладка ответа поиска: одно лучшее совпадение сверху, под ним короткие разделы без него.
nonisolated struct SearchLayout {
    enum Best {
        case artist(ArtistID3)
        case song(Song)
        case album(AlbumID3)
    }

    static let songLimit = 5
    static let albumLimit = 4

    private(set) var best: Best?
    private(set) var songs: [Song]
    private(set) var albums: [AlbumID3]
    private(set) var artists: [ArtistID3]
    let playlists: [Playlist]

    /// Точное имя исполнителя сильнее точного названия песни, песня сильнее альбома. Недописанное имя
    /// исполнителя тоже поднимает его, но слабее любого точного совпадения.
    init(query: String, songs: [Song], albums: [AlbumID3], artists: [ArtistID3], playlists: [Playlist]) {
        self.songs = songs
        self.albums = albums
        self.artists = artists
        self.playlists = playlists

        let wanted = Self.normalized(query)
        guard !wanted.isEmpty else { return }
        if let index = artists.firstIndex(where: { Self.normalized($0.name) == wanted }) {
            best = .artist(self.artists.remove(at: index))
        } else if let index = songs.firstIndex(where: { Self.normalized($0.title) == wanted }) {
            best = .song(self.songs.remove(at: index))
        } else if let index = albums.firstIndex(where: { Self.normalized($0.name) == wanted }) {
            best = .album(self.albums.remove(at: index))
        } else if wanted.count >= 3,
                  let index = artists.firstIndex(where: { Self.normalized($0.name).hasPrefix(wanted) }) {
            best = .artist(self.artists.remove(at: index))
        }
    }

    var isEmpty: Bool { best == nil && songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }
    var topSongs: [Song] { Array(songs.prefix(Self.songLimit)) }
    var topAlbums: [AlbumID3] { Array(albums.prefix(Self.albumLimit)) }
    var hasMoreSongs: Bool { songs.count > Self.songLimit }
    var hasMoreAlbums: Bool { albums.count > Self.albumLimit }

    static func matching(_ playlists: [Playlist], query: String) -> [Playlist] {
        let wanted = normalized(query)
        guard !wanted.isEmpty else { return [] }
        return playlists.filter { normalized(PlaylistDisplayName.of($0.name)).contains(wanted) }
    }

    /// Без регистра, диакритики и лишних пробелов: «aime» находит «Aimé», «ё» равно «е».
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
