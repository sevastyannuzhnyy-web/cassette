// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Testing
import Foundation
import SwiftSonic
@testable import Cassette

/// A library whose album list is already cached, and whose fresh fetch reports what the screen
/// showed at the moment it started.
@MainActor
private final class CachedAlbumsLibraryStub: LibraryServiceProtocol {
    var cached: [AlbumID3]?
    var fresh: [AlbumID3] = []
    var onFetch: () -> Void = {}

    func allAlbums() async throws -> [AlbumID3] {
        onFetch()
        return fresh
    }
    func cachedAllAlbums() async -> [AlbumID3]? { cached }

    func coverArtURL(id: String, size: Int?) async -> URL? { nil }
    func streamURL(songId: String) async -> URL? { nil }
    func findArtist(byName name: String) async -> ArtistID3? { nil }
    func scrobble(songId: String, submission: Bool) async {}
    func artists() async throws -> [ArtistIndex] { throw URLError(.unknown) }
    func artist(id: String) async throws -> ArtistID3 { throw URLError(.unknown) }
    func album(id: String) async throws -> AlbumID3 { throw URLError(.unknown) }
    func fetchAllTracks(forArtistID artistID: String) async throws -> [DisplayableSong] { throw URLError(.unknown) }
    func playlists() async throws -> [Playlist] { throw URLError(.unknown) }
    func playlist(id: String) async throws -> PlaylistWithSongs { throw URLError(.unknown) }
    func search(_ query: String) async throws -> SearchResult3 { throw URLError(.unknown) }
    func star(songIds: [String], albumIds: [String], artistIds: [String]) async throws { throw URLError(.unknown) }
    func unstar(songIds: [String], albumIds: [String], artistIds: [String]) async throws { throw URLError(.unknown) }
    func getStarred2() async throws -> Starred2 { throw URLError(.unknown) }
    func recentlyAddedAlbums(size: Int) async throws -> [AlbumID3] { throw URLError(.unknown) }
    func allSongs(offset: Int, count: Int) async throws -> [Song] { throw URLError(.unknown) }
    func recentlyPlayedAlbums(size: Int) async throws -> [AlbumID3] { throw URLError(.unknown) }
    func mostPlayedAlbums(size: Int) async throws -> [AlbumID3] { throw URLError(.unknown) }
    func randomSongs(size: Int) async throws -> [Song] { throw URLError(.unknown) }
    func songsByGenre(_ genre: String, count: Int) async throws -> [Song] { throw URLError(.unknown) }
    func smartShuffleQueue(targetSize: Int) async throws -> [DisplayableSong] { throw URLError(.unknown) }
    func similarBackfillQueue(targetSize: Int, excludedIds: Set<String>) async throws -> [DisplayableSong] { throw URLError(.unknown) }
    func savePlayQueue(songIds: [String], currentIndex: Int, positionSeconds: Double) async throws { throw URLError(.unknown) }
    func getPlayQueue() async throws -> SavedPlayQueue? { throw URLError(.unknown) }
    func getArtistInfo(forArtistID artistID: String, count: Int) async throws -> ArtistInfo { throw URLError(.unknown) }
    func getArtistMBID(forArtistID artistID: String) async throws -> String? { throw URLError(.unknown) }
    func topSongs(artist: String, count: Int) async throws -> [DisplayableSong] { throw URLError(.unknown) }
    func instantMix(from seed: InstantMixSeed, count: Int) async throws -> [DisplayableSong] { throw URLError(.unknown) }
}

@Suite("Album list — opens on the cached list")
@MainActor
struct AlbumListViewModelCacheTests {
    private func album(_ id: String) -> AlbumID3 {
        AlbumID3(id: id, name: id, songCount: 1, duration: 60)
    }

    @Test("shows the cached albums before the fresh fetch, then the fresh ones")
    func cachedFirst() async {
        let library = CachedAlbumsLibraryStub()
        library.cached = [album("a")]
        library.fresh = [album("a"), album("b")]
        let vm = AlbumListViewModel(libraryService: library)
        var shownWhileFetching: [String] = []
        library.onFetch = { shownWhileFetching = vm.albums.map(\.id) }

        await vm.load()

        #expect(shownWhileFetching == ["a"])
        #expect(vm.albums.map(\.id) == ["a", "b"])
    }

    @Test("with nothing cached the list waits for the fetch")
    func nothingCached() async {
        let library = CachedAlbumsLibraryStub()
        library.fresh = [album("a")]
        let vm = AlbumListViewModel(libraryService: library)
        var shownWhileFetching: [String] = ["sentinel"]
        library.onFetch = { shownWhileFetching = vm.albums.map(\.id) }

        await vm.load()

        #expect(shownWhileFetching.isEmpty)
        #expect(vm.albums.map(\.id) == ["a"])
    }
}
