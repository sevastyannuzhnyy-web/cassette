// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import SwiftData
import Testing
@testable import Cassette

@MainActor
@Suite("Удаление сервера и чужие адреса")
struct ServerRemovalTests {

    @Test("удалили сервер: стёрто его, чужое на месте, приложение снова просит сервер")
    func removalErasesOnlyThatServer() async throws {
        let history = SharedStorageKey.recentlyPlayedItems.rawValue
        SharedStorage.defaults.set(Data("[]".utf8), forKey: history)
        UserDefaults.standard.set(["потише"], forKey: WaveModel.recentAsksKey)
        let app = try AppContainer(inMemory: true)
        #expect(app.waveModel.recentAsks == ["потише"])
        let config = ServerConfig(displayName: "Дом", baseURL: "http://127.0.0.1:9", username: "u", isActive: true)
        let id = config.id, other = UUID()
        let context = ModelContext(app.modelContainer)
        context.insert(config)
        for server in [id, other] {
            context.insert(FavoriteRecord(itemType: .song, itemId: "s-\(server)", starredDate: .now, serverId: server))
            context.insert(SearchHistoryEntry(itemId: "s", itemType: "song", displayName: "Песня", coverArtId: nil,
                                              serverId: server.uuidString))
        }
        try context.save()
        app.serverState.servers = [ServerSnapshot(from: config)]
        app.serverState.activeServer = app.serverState.servers.first
        try app.pinService.pin(itemType: .album, itemId: "a", displayName: "Альбом", displaySubtitle: "", coverArtId: nil,
                               serverId: id, at: nil)
        app.playerState.queue = [WaveAPIFixtures.track("t1").displayableSong]

        try await app.removeServer(id: id)

        let after = ModelContext(app.modelContainer)
        #expect(app.serverState.activeServer == nil)
        #expect(app.playerState.queue.isEmpty)
        #expect(app.pinService.currentPinnedCount() == 0)
        #expect(SharedStorage.defaults.data(forKey: history) == nil)
        #expect(app.waveModel.recentAsks.isEmpty)
        #expect(try after.fetchCount(FetchDescriptor<ServerConfig>()) == 0)
        #expect(try after.fetch(FetchDescriptor<FavoriteRecord>()).map(\.serverId) == [other])
        #expect(try after.fetch(FetchDescriptor<SearchHistoryEntry>()).map(\.serverId) == [other.uuidString])
    }

    @Test("заголовки сервера уходят станции только на его же адресе", arguments: [
        ("https://music.example.com/radio", true), ("https://MUSIC.example.com:443/radio", true),
        ("http://music.example.com/radio", false), ("https://music.example.com:8443/radio", false),
        ("https://radio.example.org/live", false)
    ])
    func headersStayOnTheServer(station: String, isAllowed: Bool) throws {
        let url = try #require(URL(string: station))
        #expect(url.isSameOrigin(as: URL(string: "https://music.example.com")) == isAllowed)
        #expect(!url.isSameOrigin(as: nil))
    }

    @Test("адрес сервера поменяли: для волны это другой сервер")
    func editedServerIsAnotherWaveServer() throws {
        let id = UUID()
        func key(_ url: String, _ user: String) -> String {
            ServerSnapshot(from: ServerConfig(id: id, displayName: "Дом", baseURL: url, username: user, isActive: true)).widgetPicksKey
        }
        #expect(key("http://a", "u") != key("http://b", "u"))
        #expect(key("http://a", "u") != key("http://a", "v"))
    }
}
