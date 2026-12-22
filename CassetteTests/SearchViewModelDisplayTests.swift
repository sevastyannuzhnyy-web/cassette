import Testing
import Foundation
import SwiftSonic
@testable import Cassette

/// Answers each query with one song named after it; a query with a gate waits for `open()`.
@MainActor
private final class GatedSearchStub: LibraryServiceProtocol {
    var gates: [String: WaveGate] = [:]
    var failing: Set<String> = []
    /// Queries whose answer has no songs at all.
    var empty: Set<String> = []
    var playlistNames: [String] = []
    /// Сколько песен отдаёт полный список страницами.
    var pagedTotal = 0
    var ignoresOffset = false
    private(set) var offsets: [Int] = []

    func search(_ query: String, more kind: SearchMoreKind, offset: Int, count: Int) async throws -> SearchResult3 {
        offsets.append(offset)
        if failing.contains(query) { throw URLError(.timedOut) }
        let start = ignoresOffset ? 0 : offset
        let songs = (start..<max(start, min(pagedTotal, start + count))).map { #"{"id":"\#($0)","title":"\#($0)","isDir":false}"# }
        return try JSONDecoder().decode(SearchResult3.self, from: Data(#"{"song":[\#(songs.joined(separator: ","))]}"#.utf8))
    }

    func search(_ query: String) async throws -> SearchResult3 {
        await gates[query]?.pass()
        if failing.contains(query) { throw URLError(.timedOut) }
        let json = empty.contains(query) ? "{}" : #"{"song":[{"id":"\#(query)","title":"\#(query)","isDir":false}]}"#
        return try JSONDecoder().decode(SearchResult3.self, from: Data(json.utf8))
    }

    func artists() async throws -> [ArtistIndex] { throw URLError(.unknown) }
    func artist(id: String) async throws -> ArtistID3 { throw URLError(.unknown) }
    func album(id: String) async throws -> AlbumID3 { throw URLError(.unknown) }
    func fetchAllTracks(forArtistID artistID: String) async throws -> [DisplayableSong] { throw URLError(.unknown) }
    func playlists() async throws -> [Playlist] {
        try playlistNames.map {
            let json = #"{"id":"\#($0)","name":"\#($0)","songCount":1,"duration":1,"created":"2026-01-01T00:00:00.000Z","changed":"2026-01-01T00:00:00.000Z"}"#
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { _ in Date(timeIntervalSince1970: 0) }
            return try decoder.decode(Playlist.self, from: Data(json.utf8))
        }
    }
    func playlist(id: String) async throws -> PlaylistWithSongs { throw URLError(.unknown) }
    func coverArtURL(id: String, size: Int?) async -> URL? { nil }
    func streamURL(songId: String) async -> URL? { nil }
    func star(songIds: [String], albumIds: [String], artistIds: [String]) async throws { throw URLError(.unknown) }
    func unstar(songIds: [String], albumIds: [String], artistIds: [String]) async throws { throw URLError(.unknown) }
    func getStarred2() async throws -> Starred2 { throw URLError(.unknown) }
    func recentlyAddedAlbums(size: Int) async throws -> [AlbumID3] { throw URLError(.unknown) }
    func allAlbums() async throws -> [AlbumID3] { throw URLError(.unknown) }
    func allSongs(offset: Int, count: Int) async throws -> [Song] { [] }
    func scrobble(songId: String, submission: Bool) async {}
    func recentlyPlayedAlbums(size: Int) async throws -> [AlbumID3] { throw URLError(.unknown) }
    func mostPlayedAlbums(size: Int) async throws -> [AlbumID3] { throw URLError(.unknown) }
    func songsByGenre(_ genre: String, count: Int) async throws -> [Song] { [] }
    func randomSongs(size: Int) async throws -> [Song] { throw URLError(.unknown) }
    func smartShuffleQueue(targetSize: Int) async throws -> [DisplayableSong] { throw URLError(.unknown) }
    func similarBackfillQueue(targetSize: Int, excludedIds: Set<String>) async throws -> [DisplayableSong] { throw URLError(.unknown) }
    func savePlayQueue(songIds: [String], currentIndex: Int, positionSeconds: Double) async throws { throw URLError(.unknown) }
    func getPlayQueue() async throws -> SavedPlayQueue? { throw URLError(.unknown) }
    func getArtistInfo(forArtistID artistID: String, count: Int) async throws -> ArtistInfo { throw URLError(.unknown) }
    func getArtistMBID(forArtistID artistID: String) async throws -> String? { nil }
    func findArtist(byName name: String) async -> ArtistID3? { nil }
    func topSongs(artist: String, count: Int) async throws -> [DisplayableSong] { [] }
    func instantMix(from seed: InstantMixSeed, count: Int) async throws -> [DisplayableSong] { [] }
}

@Suite("SearchViewModel — results stay while typing")
@MainActor
struct SearchViewModelDisplayTests {

    private func makeVM(_ stub: GatedSearchStub, online: Bool = true) -> SearchViewModel {
        let state = ServerState()
        state.isOnline = online
        return SearchViewModel(libraryService: stub, serverState: state, debounce: .zero)
    }

    private func songIds(_ vm: SearchViewModel) -> [String] {
        (vm.searchResults?.song ?? []).map(\.id)
    }

    @Test("новый запрос в пути: прежние результаты на месте, помечены как обновляемые")
    func previousResultsStayWhileRefreshing() async {
        let stub = GatedSearchStub()
        let vm = makeVM(stub)
        await vm.search(query: "metal")
        #expect(vm.display == .results(refreshing: false))

        let gate = WaveGate()
        stub.gates["metallica"] = gate
        let next = Task { await vm.search(query: "metallica") }
        await gate.arrived()
        #expect(vm.isSearching)
        #expect(vm.display == .results(refreshing: true))
        #expect(songIds(vm) == ["metal"])

        gate.open()
        await next.value
        #expect(vm.display == .results(refreshing: false))
        #expect(songIds(vm) == ["metallica"])
    }

    @Test("первый запрос: большая крутилка, пока результатов не было")
    func firstQueryShowsLoading() async {
        let stub = GatedSearchStub()
        let vm = makeVM(stub)
        #expect(vm.display == .idle)

        let gate = WaveGate()
        stub.gates["metal"] = gate
        let first = Task { await vm.search(query: "metal") }
        await gate.arrived()
        #expect(vm.display == .loading)

        gate.open()
        await first.value
        #expect(vm.display == .results(refreshing: false))
    }

    @Test("ответ старого запроса, пришедший после нового, отброшен")
    func lateReplyOfOlderQueryIsDropped() async {
        let stub = GatedSearchStub()
        let vm = makeVM(stub)
        let gate = WaveGate()
        stub.gates["metal"] = gate
        // Повтор после ошибки идёт своей задачей: .task(id:) её не отменяет.
        let older = Task { await vm.search(query: "metal") }
        await gate.arrived()

        await vm.search(query: "metallica")
        #expect(songIds(vm) == ["metallica"])

        gate.open()
        await older.value
        #expect(songIds(vm) == ["metallica"])
        #expect(vm.isSearching == false)
        #expect(vm.display == .results(refreshing: false))
    }

    @Test("ошибка и «ничего не нашлось» различаются; ошибка не оставляет чужих результатов")
    func errorAndEmptyDiffer() async {
        let stub = GatedSearchStub()
        stub.empty = ["zzz"]
        stub.failing = ["down"]
        let vm = makeVM(stub)

        await vm.search(query: "zzz")
        #expect(vm.display == .empty)

        await vm.search(query: "metal")
        await vm.search(query: "down")
        #expect(vm.display == .failed)
        #expect(vm.searchResults == nil)
    }

    @Test("стёр запрос: сразу пусто, без запроса; офлайн — загрузки")
    func clearedAndOffline() async {
        let stub = GatedSearchStub()
        let vm = makeVM(stub)
        await vm.search(query: "metal")
        await vm.search(query: "")
        #expect(vm.display == .idle)
        #expect(vm.searchResults == nil)

        let offline = makeVM(stub, online: false)
        await offline.search(query: "metal")
        #expect(offline.display == .offline)
    }

    @Test("плейлист находится по имени, даже если больше ничего нет")
    func playlistsAreFound() async {
        let stub = GatedSearchStub()
        stub.empty = ["дорог"]
        stub.playlistNames = ["В дорогу", "Спорт"]
        let vm = makeVM(stub)
        await vm.search(query: "дорог")
        await vm.playlistsTask?.value
        #expect(vm.layout?.playlists.map(\.name) == ["В дорогу"])
        #expect(vm.display == .results(refreshing: false))
    }
}

@Suite("Поиск — полный список страницами")
@MainActor
struct SearchMoreViewModelTests {

    private func makeVM(_ stub: GatedSearchStub) -> SearchMoreViewModel {
        SearchMoreViewModel(target: SearchMoreTarget(query: "metal", kind: .songs), libraryService: stub)
    }

    @Test("страницы идут подряд, короткая последняя")
    func pages() async {
        let stub = GatedSearchStub()
        stub.pagedTotal = 70
        let vm = makeVM(stub)
        await vm.loadNext()
        #expect(vm.songs.count == 50)
        #expect(!vm.isComplete)
        await vm.loadNext()
        await vm.loadNext()
        #expect(vm.songs.count == 70)
        #expect(vm.isComplete)
        #expect(stub.offsets == [0, 50])
    }

    @Test("сервер без смещения не заводит бесконечный круг")
    func ignoredOffset() async {
        let stub = GatedSearchStub()
        stub.pagedTotal = 200
        stub.ignoresOffset = true
        let vm = makeVM(stub)
        await vm.loadNext()
        await vm.loadNext()
        #expect(vm.songs.count == 50)
        #expect(vm.isComplete)
    }

    @Test("ошибка видна, повтор продолжает с того же места")
    func retry() async {
        let stub = GatedSearchStub()
        stub.pagedTotal = 60
        let vm = makeVM(stub)
        await vm.loadNext()
        stub.failing = ["metal"]
        await vm.loadNext()
        #expect(vm.error != nil)
        #expect(vm.songs.count == 50)
        stub.failing = []
        await vm.loadNext()
        #expect(vm.error == nil)
        #expect(vm.songs.count == 60)
    }
}
