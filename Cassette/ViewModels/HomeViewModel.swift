// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Observation
import SwiftSonic

@Observable
@MainActor
final class HomeViewModel {
    private(set) var recentAlbums: [AlbumID3] = []
    private(set) var recentlyPlayed: [AlbumID3] = []
    private(set) var mostPlayed: [AlbumID3] = []
    var isLoading = false
    var error: UserFacingError?
    /// Обложки для плиток медиатеки на Главной (iPhone): последнее любимое, первый плейлист,
    /// фото самого слушаемого исполнителя. Не загрузилось → плитка без обложки.
    private(set) var latestFavoriteCoverArtId: String?
    private(set) var firstPlaylist: Playlist?
    private(set) var topArtistCoverArtId: String?

    private let libraryService: any LibraryServiceProtocol

    init(libraryService: any LibraryServiceProtocol) {
        self.libraryService = libraryService
    }

    func load() async {
        isLoading = true
        error = nil
        do {
            async let added = libraryService.recentlyAddedAlbums(size: 60)
            async let played = libraryService.recentlyPlayedAlbums(size: 20)
            async let most = libraryService.mostPlayedAlbums(size: 20)
            let (a, p, m) = try await (added, played, most)
            recentAlbums = a
            recentlyPlayed = p
            mostPlayed = m
        } catch {
            self.error = UserFacingError.from(error)
        }
        isLoading = false
    }

    /// Вызывать после `load()`: исполнитель берётся из `mostPlayed`. Ошибки молча оставляют плитку без обложки.
    func loadLibraryArtwork() async {
        async let starred = try? libraryService.getStarred2()
        async let playlists = try? libraryService.playlists()
        topArtistCoverArtId = await Self.artistCover(among: (mostPlayed + recentlyPlayed + recentAlbums).compactMap(\.artistId)) { [libraryService] id in
            (try? await libraryService.artist(id: id))?.coverArt
        }
        if let starred = await starred {
            let albums = (starred.album ?? []).map { (date: $0.starred, cover: $0.coverArt ?? $0.id) }
            let songs = (starred.song ?? []).map { (date: $0.starred, cover: $0.coverArt ?? $0.id) }
            latestFavoriteCoverArtId = (albums + songs)
                .max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }?.cover
        }
        // Первый по порядку сервера, как наверху раздела. «Последний изменённый» почти всегда
        // оказывался авто-плейлистом настроения с абстрактным градиентом вместо обложек.
        firstPlaylist = await playlists?.first
    }

    /// Фото первого из самых слушаемых, у кого оно есть. Нет ни у кого → сам исполнитель: плитка
    /// покажет силуэт, а не пустой круг.
    static func artistCover(among artistIds: [String], cover: (String) async -> String?) async -> String? {
        var seen = Set<String>()
        let candidates = artistIds.filter { seen.insert($0).inserted }.prefix(4)
        for id in candidates {
            if let cover = await cover(id) { return cover }
        }
        return candidates.first
    }
}
