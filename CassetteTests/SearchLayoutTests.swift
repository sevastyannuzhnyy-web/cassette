import Testing
import Foundation
import SwiftSonic
@testable import Cassette

@Suite("Поиск — лучшее совпадение и короткие разделы")
@MainActor
struct SearchLayoutTests {

    private func results(songs: [String] = [], albums: [String] = [], artists: [String] = []) throws -> SearchResult3 {
        let body: [String: Any] = [
            "song": songs.map { ["id": "s-\($0)", "title": $0, "isDir": false] },
            "album": albums.map { ["id": "al-\($0)", "name": $0, "songCount": 1, "duration": 1] },
            "artist": artists.map { ["id": "ar-\($0)", "name": $0, "albumCount": 1] },
        ]
        return try JSONDecoder().decode(SearchResult3.self, from: JSONSerialization.data(withJSONObject: body))
    }

    private func layout(_ query: String, songs: [String] = [], albums: [String] = [], artists: [String] = []) throws -> SearchLayout {
        let found = try results(songs: songs, albums: albums, artists: artists)
        return SearchLayout(query: query, songs: found.song ?? [], albums: found.album ?? [], artists: found.artist ?? [], playlists: [])
    }

    private func bestName(_ layout: SearchLayout) -> String? {
        switch layout.best {
        case .artist(let artist): "исполнитель \(artist.name)"
        case .song(let song): "песня \(song.title)"
        case .album(let album): "альбом \(album.name)"
        case nil: nil
        }
    }

    @Test("точное имя исполнителя сильнее одноимённого альбома и песни")
    func exactArtistWins() throws {
        let result = try layout("metallica ", songs: ["Metallica"], albums: ["Metallica"], artists: ["Kitsune", "Metallica"])
        #expect(bestName(result) == "исполнитель Metallica")
        #expect(result.artists.map(\.name) == ["Kitsune"])
        #expect(result.albums.count == 1)
    }

    @Test("точное название песни поднимает её над остальными и не повторяется ниже")
    func exactSongWins() throws {
        let result = try layout("one", songs: ["One Of These Nights", "One", "Halo"], albums: ["One By One"], artists: ["KRS-One"])
        #expect(bestName(result) == "песня One")
        #expect(result.songs.map(\.title) == ["One Of These Nights", "Halo"])
    }

    @Test("недописанное имя исполнителя поднимает его, если точного совпадения нет")
    func artistPrefix() throws {
        #expect(bestName(try layout("metal", artists: ["KITSUNE OF METAL GOD", "Metallica"])) == "исполнитель Metallica")
        #expect(bestName(try layout("me", artists: ["Metallica"])) == nil)
    }

    @Test("регистр, диакритика и ё не мешают")
    func folding() throws {
        #expect(bestName(try layout("aime", artists: ["Aimé"])) == "исполнитель Aimé")
        #expect(bestName(try layout("елка", songs: ["Ёлка"])) == "песня Ёлка")
    }

    @Test("разделы короткие, «Все» только когда есть что показать ещё")
    func limits() throws {
        let many = try layout("x", songs: (1...6).map { "S\($0)" }, albums: (1...4).map { "A\($0)" })
        #expect(many.topSongs.count == 5)
        #expect(many.hasMoreSongs)
        #expect(many.topAlbums.count == 4)
        #expect(!many.hasMoreAlbums)
    }
}
