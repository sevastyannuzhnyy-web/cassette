// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import Testing
@testable import Cassette

@MainActor
@Suite("Виджет «Что включить?»")
struct WidgetPicksTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendar
    }

    /// Вторник, 22 декабря 2026.
    private func tuesday(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: hour, minute: minute))!
    }

    private func pick(_ id: String, cover: String? = nil) -> SharedPick {
        SharedPick(id: id, title: "\(id) (2011 Remaster)", shownTitle: id, artist: "Radiohead", album: "Kid A", albumID: "al",
                   coverArtFilename: cover.map { "\($0).jpg" }, duration: 200, loved: false)
    }

    private func picks(_ count: Int, builtAt: Date = Date()) -> SharedPicks {
        SharedPicks(serverKey: "s", builtAt: builtAt, items: (0..<count).map { pick("\($0)") })
    }

    // MARK: Время

    @Test("части суток меняются в 5, 12, 18 и 23")
    func moments() {
        let expected = [(4, "ночь"), (5, "утро"), (11, "утро"), (12, "день"), (17, "день"), (18, "вечер"), (22, "вечер"), (23, "ночь")]
        for (hour, part) in expected {
            #expect(SharedPicks.moment(tuesday(hour, 59), calendar: calendar) == "Вторник, \(part)")
        }
        #expect(SharedPicks.moment(tuesday(24), calendar: calendar) == "Среда, ночь")
    }

    @Test("шапка виджета и подпись экрана подборки говорят одно и то же")
    func sameMomentAsScreen() {
        for hour in 0..<24 {
            #expect(SharedPicks.moment(tuesday(hour), calendar: calendar) == WavePicksText.moment(tuesday(hour), calendar: calendar))
        }
    }

    @Test("подборка устаревает ровно через 6 часов")
    func staleness() {
        let picks = picks(3, builtAt: tuesday(9))
        #expect(!picks.isStale(at: tuesday(14, 59)))
        #expect(picks.isStale(at: tuesday(15)))
    }

    @Test("виджет сам меняется на границах суток и в момент устаревания")
    func timeline() {
        let dates = SharedPicks.timelineDates(from: tuesday(13), builtAt: tuesday(9), calendar: calendar)
        #expect(dates == [tuesday(13), tuesday(15), tuesday(18), tuesday(23), tuesday(24), tuesday(29), tuesday(36)])
    }

    @Test("уже устаревшая подборка и её отсутствие лишних точек не дают")
    func timelineWithoutFutureStale() {
        let turns = [tuesday(13), tuesday(18), tuesday(23), tuesday(24), tuesday(29), tuesday(36)]
        #expect(SharedPicks.timelineDates(from: tuesday(13), builtAt: tuesday(1), calendar: calendar) == turns)
        #expect(SharedPicks.timelineDates(from: tuesday(13), builtAt: nil, calendar: calendar) == turns)
        // Устаревает ровно на границе: одна точка, не две.
        #expect(SharedPicks.timelineDates(from: tuesday(13), builtAt: tuesday(12), calendar: calendar) == turns)
    }

    // MARK: Тройки

    @Test("тройки идут по кругу, в том числе не кратно трём и когда песен меньше трёх",
          arguments: [(7, 0, ["0", "1", "2"]), (7, 2, ["6", "0", "1"]), (7, 3, ["2", "3", "4"]), (6, 2, ["0", "1", "2"]),
                      (3, 5, ["0", "1", "2"]), (2, 0, ["0", "1"]), (1, 4, ["0"]), (0, 1, [])])
    func rows(count: Int, page: Int, ids: [String]) {
        #expect(picks(count).rows(page: page).map(\.id) == ids)
    }

    @Test("кнопка «Другие треки» есть, только когда другие есть")
    func hasMore() {
        #expect(!picks(3).hasMore)
        #expect(picks(4).hasMore)
    }

    // MARK: Формат

    @Test("поля в app group не переименованы: подборка прошлой сборки читается")
    func storedFormat() throws {
        let json = #"""
        {"serverKey":"s","builtAt":0,"items":[{"id":"1","title":"T (Remastered)","shownTitle":"T","artist":"A","album":"B",
        "albumID":"al","coverArtFilename":"c.jpg","duration":200,"loved":true}]}
        """#
        let picks = try JSONDecoder().decode(SharedPicks.self, from: Data(json.utf8))
        #expect(picks.items == [SharedPick(id: "1", title: "T (Remastered)", shownTitle: "T", artist: "A", album: "B", albumID: "al",
                                           coverArtFilename: "c.jpg", duration: 200, loved: true)])
        #expect(try JSONDecoder().decode(SharedPicks.self, from: JSONEncoder().encode(picks)) == picks)
    }

    @Test("песня подборки доходит до виджета и обратно в плеер целой")
    func pickRoundTrip() {
        let track = WaveTrack(id: "1", title: "T (2011 Remaster)", artist: "A", album: "B", albumId: "al", coverArt: nil,
                              duration: 200, x: 0.5, y: 0.5, energySource: .audiomuse, isNew: false, why: "")
        let shared = SharedPick(pick: WavePick(track: track, reason: "Любимое", loved: true))
        #expect(shared.shownTitle == "T")
        #expect(shared.loved)
        #expect(shared.coverArtFilename == "al.jpg")
        #expect(shared.displayableSong == track.displayableSong)
    }

    // MARK: Запись

    /// Свои defaults и папка обложек: виджеты симулятора и другие тесты их не видят.
    private final class Rig {
        let container: AppContainer
        let service: WidgetSyncService
        let defaults: UserDefaults
        let folder: URL
        private let suite = "widget-picks-\(UUID().uuidString)"

        var stored: SharedPicks? { SharedPicks.load(from: defaults) }
        var key: String { container.serverState.activeServer?.widgetPicksKey ?? "" }
        var covers: Set<String> {
            Set((try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "shared").path)) ?? [])
        }

        init(localCovers: [String] = []) throws {
            container = try AppContainer(inMemory: true)
            defaults = try #require(UserDefaults(suiteName: suite))
            folder = FileManager.default.temporaryDirectory.appending(path: suite)
            let local = folder.appending(path: "local")
            try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
            let pixel = try #require(Data(base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
            for id in localCovers { try pixel.write(to: local.appending(path: id)) }
            service = WidgetSyncService(
                dominantColorExtractor: container.dominantColorExtractor, modelContainer: container.modelContainer,
                artworkCache: container.artworkImageCache, coversDirectory: local, serverState: container.serverState,
                defaults: defaults, sharedCoversDirectory: folder.appending(path: "shared")
            )
            signIn("u")
        }

        func signIn(_ username: String) {
            container.serverState.activeServer = ServerSnapshot(from: ServerConfig(
                displayName: "Test", baseURL: "http://127.0.0.1:9", username: username, isActive: true))
        }

        func cleanUp() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @Test("новая подборка ложится в app group и открывается с первой тройки")
    func saves() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.service.savePicks([pick("a")], serverKey: rig.key, builtAt: tuesday(9))
        SharedPicks.turnPage(in: rig.defaults)
        #expect(SharedPicks.page(in: rig.defaults) == 1)

        await rig.service.savePicks([pick("b"), pick("c")], serverKey: rig.key, builtAt: tuesday(10))

        #expect(rig.stored == SharedPicks(serverKey: rig.key, builtAt: tuesday(10), items: [pick("b"), pick("c")]))
        #expect(SharedPicks.page(in: rig.defaults) == 0)
    }

    @Test("пустой ответ и опоздавшая старая подборка показанную не затирают")
    func keepsNewer() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.service.savePicks([pick("a")], serverKey: rig.key, builtAt: tuesday(10))
        await rig.service.savePicks([], serverKey: rig.key, builtAt: tuesday(11))
        await rig.service.savePicks([pick("old")], serverKey: rig.key, builtAt: tuesday(9))
        #expect(rig.stored?.items.map(\.id) == ["a"])
    }

    @Test("«Не в волну» убирает песню, возраст подборки прежний")
    func hides() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        await rig.service.savePicks([pick("a"), pick("b")], serverKey: rig.key, builtAt: tuesday(9))
        await rig.service.hidePicks(["a"])
        #expect(rig.stored?.items.map(\.id) == ["b"])
        #expect(rig.stored?.builtAt == tuesday(9))
    }

    @Test("вышел или вошёл под другим: прежней подборки нет, опоздавшая для прежнего сервера не ложится")
    func clearsOnSignOut() async throws {
        let rig = try Rig()
        defer { rig.cleanUp() }
        let old = rig.key
        await rig.service.savePicks([pick("a")], serverKey: old)
        await rig.service.clearPicks(unlessFrom: old)
        #expect(rig.stored != nil)

        rig.container.serverState.activeServer = nil
        await rig.service.clearPicks(unlessFrom: nil)
        #expect(rig.stored == nil)

        rig.signIn("other")
        await rig.service.savePicks([pick("a")], serverKey: old)
        #expect(rig.stored == nil)
    }

    @Test("обложки подборки ложатся в app group, обложки прошлой убираются")
    func covers() async throws {
        let rig = try Rig(localCovers: ["c1", "c2", "c3"])
        defer { rig.cleanUp() }
        await rig.service.savePicks([pick("a", cover: "c1"), pick("b", cover: "c2")], serverKey: rig.key, builtAt: tuesday(9))
        #expect(rig.covers == ["c1.jpg", "c2.jpg"])
        await rig.service.savePicks([pick("b", cover: "c2"), pick("c", cover: "c3")], serverKey: rig.key, builtAt: tuesday(10))
        #expect(rig.covers == ["c2.jpg", "c3.jpg"])
    }
}
