import Foundation
import SwiftData
import Testing
@testable import Cassette

/// Повторяемый случай: тест видит ту же раскладку на каждом прогоне.
struct WaveSeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Кэш прослушанного: файлы есть только у `cached`.
nonisolated final class WaveFakeStreamCache: AudioStreamCacheProtocol, @unchecked Sendable {
    let cached: Set<String>
    init(cached: Set<String>) { self.cached = cached }
    var usedBytes: Int64 { 0 }
    var trackCount: Int { cached.count }
    func cachedURL(forSongId songId: String, serverId: UUID) async -> URL? {
        cached.contains(songId) ? URL(fileURLWithPath: "/tmp/\(songId)") : nil
    }
    func touch(songId: String, serverId: UUID) async {}
    func store(data: Data, forSongId songId: String, serverId: UUID, mimeType: String) async throws -> URL {
        URL(fileURLWithPath: "/tmp/\(songId)")
    }
    func setMaxTracks(_ value: Int) async {}
    func invalidate(songId: String, serverId: UUID) async {}
    func clearAll() async {}
    func clearAllForServer(_ serverId: UUID) async {}
}

@Suite("Wave picks («Что включить?»)")
@MainActor
struct WavePicksTests {

    final class Clock { var now = Date(timeIntervalSince1970: 0) }

    struct Harness {
        let model: WaveModel
        let player: WaveFakePlayer
        let server: WaveServerStub
        let transport: WaveStubTransport
        let toast: ToastService
        let clock: Clock
    }

    /// Своё хранилище на тест: последняя подборка не течёт между тестами и в настоящее приложение.
    nonisolated private static func makeStore() -> UserDefaults {
        UserDefaults(suiteName: "WavePicksTests-\(UUID().uuidString)")!
    }

    private func makeHarness(store: UserDefaults = makeStore()) -> Harness {
        let clock = Clock()
        let server = WaveServerStub()
        let transport = WaveStubTransport { try await server.handle($0) }
        let client = WaveClient(transport: transport, cacheDirectory: nil, endpoint: { WaveAPIFixtures.endpoint })
        let player = WaveFakePlayer()
        let toast = ToastService()
        let model = WaveModel(client: client, playerService: player, favoritesService: WaveFakeFavorites(),
                              toastService: toast, dislikeUndoWindow: .seconds(3600), now: { clock.now },
                              picksStore: store)
        player.observer = model
        return Harness(model: model, player: player, server: server, transport: transport, toast: toast, clock: clock)
    }

    private func settle(_ h: Harness) async {
        h.model.playerStateDidChange()
        await h.model.eventTask?.value
        await h.model.tailTask?.value
    }

    private func requests(_ h: Harness, _ path: String) -> Int {
        h.transport.requests.filter { $0.url?.lastPathComponent == path }.count
    }

    private static func song(_ id: String, artist: String) -> DisplayableSong {
        DisplayableSong(id: id, title: "Song \(id)", artist: artist, albumId: "al-\(id)", albumName: "Album",
                        artistId: nil, genre: nil, duration: 200, trackNumber: nil, isDownloaded: false,
                        coverArtId: nil, audioFormat: nil, replayGainTrackGain: nil, replayGainTrackPeak: nil,
                        replayGainAlbumGain: nil, replayGainAlbumPeak: nil, replayGainBaseGain: nil,
                        replayGainFallbackGain: nil)
    }

    private static func device(_ id: String, artist: String, loved: Bool = false, downloaded: Bool = true) -> WaveDeviceSong {
        WaveDeviceSong(song: song(id, artist: artist), loved: loved, downloaded: downloaded)
    }

    /// 40 песен: любимое, скачанное и недавно игравшее, у многих исполнителей по нескольку песен.
    private static let fixture: [WaveDeviceSong] =
        (1...10).map { device("l\($0)", artist: "Loved \($0 % 6)", loved: true, downloaded: $0 % 2 == 0) }
        + (1...18).map { device("d\($0)", artist: "Down \($0 % 12)") }
        + (1...12).map { device("r\($0)", artist: "Recent \($0 % 9)", downloaded: false) }

    // MARK: - ISP-06: «Другие треки»

    @Test("подборка грузится: второй тап по «Другие треки» запроса не шлёт")
    func secondTapWhileLoadingSendsNothing() async {
        let h = makeHarness()
        let gate = h.server.gate("picks")
        let first = Task { await h.model.loadPicks() }
        await gate.arrived()
        #expect(h.model.picksPhase == .loading)

        await h.model.loadPicks()
        gate.open()
        await first.value

        #expect(requests(h, "picks") == 1)
        #expect(h.model.picksPhase == .ready)
    }

    @Test("каждый новый список открывается сверху, и после возврата через 30 минут тоже")
    func newListOpensFromTop() async {
        let h = makeHarness()
        await h.model.loadPicks()
        #expect(h.model.picksRevision == 1)
        await h.model.loadPicks()
        #expect(h.model.picksRevision == 2)

        h.clock.now += 29 * 60
        #expect(!h.model.picksAreStale)
        h.clock.now += 2 * 60
        #expect(h.model.picksAreStale)

        await h.model.loadPicks(keepsShown: false)
        #expect(h.model.picksRevision == 3)
        #expect(!h.model.picksAreStale)
    }

    @Test("«Другие треки» не пришли: старый список на месте, фаза не «грузится», тост")
    func failedReloadKeepsServerList() async {
        let h = makeHarness()
        await h.model.loadPicks()
        h.server.setOffline(true)

        await h.model.loadPicks(device: { Self.fixture })

        #expect(h.model.picks.map(\.id) == ["t20", "t25"])
        #expect(h.model.picksFallback == nil)
        #expect(h.model.picksPhase == .failed(WaveModel.unavailableMessage))
        #expect(h.model.picksRevision == 1)
        #expect(h.toast.current?.message == WaveModel.unavailableMessage)
    }

    @Test("устаревшая подборка при сбое сменяется подборкой из телефона")
    func staleFailureFallsBackToDevice() async {
        let h = makeHarness()
        await h.model.loadPicks()
        h.server.setOffline(true)

        await h.model.loadPicks(device: { Self.fixture }, keepsShown: false)

        #expect(h.model.picksFallback == .unreachable)
        #expect(!h.model.picks.isEmpty)
        #expect(!h.model.picks.contains { $0.id == "t20" })
        #expect(h.toast.current == nil)
    }

    // MARK: - FUN-04: подборка из телефона

    @Test("из телефона: до 20 строк, по одной на исполнителя, причины, любимое вперемешку")
    func devicePicksShape() {
        var rng = WaveSeededRandom(state: 7)
        let picks = WaveDevicePicks.picks(from: Self.fixture, using: &rng)
        let byId = Dictionary(uniqueKeysWithValues: Self.fixture.map { ($0.song.id, $0) })

        #expect(picks.count == 20)
        #expect(Set(picks.map(\.track.artist)).count == picks.count)
        for pick in picks {
            let song = byId[pick.id]!
            let reason = song.loved ? "Любимое" : song.downloaded ? "Скачано" : "Недавно играло"
            #expect(pick.reason == reason)
            #expect(pick.loved == song.loved)
        }
        // Любимое не стопкой сверху: в первых трёх строках есть и не любимое.
        #expect(picks.prefix(3).contains { !$0.loved })
        #expect(picks.prefix(3).contains { $0.loved })
        #expect(Set(picks.map(\.reason)) == ["Любимое", "Скачано", "Недавно играло"])
    }

    @Test("сервер волны не отвечает: подборка из телефона, подпись честная про сервер и про сеть")
    func unreachableServerGivesDevicePicks() async {
        let h = makeHarness()
        h.server.setOffline(true)

        await h.model.loadPicks(device: { Self.fixture })

        #expect(h.model.picksPhase == .ready)
        #expect(h.model.picksFallback == .unreachable)
        #expect(h.model.picks.count == 20)
        #expect(h.model.picksRevision == 1)
        #expect(h.toast.current == nil)
        #expect(WaveDevicePicksText.subtitle(.unreachable, isOnline: true) == "Без сервера · из того, что в телефоне")
        #expect(WaveDevicePicksText.subtitle(.unreachable, isOnline: false) == "Без сети · из того, что в телефоне")
        #expect(WaveDevicePicksText.steer(.unreachable, isOnline: true) == "Курс получится задать, когда сервер ответит")
        #expect(WaveDevicePicksText.steer(.unreachable, isOnline: false) == "Курс получится задать, когда появится сеть")
    }

    @Test("сервер не принял пароль: та же подборка из телефона, подпись про пароль")
    func authFailureGivesDevicePicks() async {
        let h = makeHarness()
        h.server.setFailure(.init(status: 401))

        await h.model.loadPicks(device: { Self.fixture })

        #expect(h.model.picksFallback == .authFailed)
        #expect(h.model.picks.count == 20)
        #expect(WaveDevicePicksText.subtitle(.authFailed, isOnline: true) == "Пароль от сервера сменился · из того, что в телефоне")
        #expect(WaveDevicePicksText.steer(.authFailed, isOnline: true) == "Курс получится задать после нового пароля")
    }

    @Test("в телефоне пусто: пустой список и подсказка про «Держать Любимое в телефоне»")
    func emptyDevice() async {
        let h = makeHarness()
        h.server.setOffline(true)

        await h.model.loadPicks(device: { [] })

        #expect(h.model.picksPhase == .ready)
        #expect(h.model.picksFallback == .unreachable)
        #expect(h.model.picks.isEmpty)
        #expect(WaveDevicePicksText.empty(.unreachable, isOnline: true)
                == "Без сервера и без скачанного. Включи «Держать Любимое в телефоне»")
        #expect(WaveDevicePicksText.empty(.unreachable, isOnline: false)
                == "Без сети и без скачанного. Включи «Держать Любимое в телефоне»")
    }

    @Test("тап из телефона: волна выключается, событий ей нет; сервер вернулся — список настоящий, песня играет дальше")
    func devicePlaySendsNothingAndSurvivesServerReturn() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t2")
        let eventsBefore = requests(h, "event")

        h.server.setOffline(true)
        // «t1» скачана: та же песня, что была головой волны.
        let songs = [Self.device("t1", artist: "Artist"), Self.device("d2", artist: "Other"),
                     Self.device("d3", artist: "Third", downloaded: false)]
        await h.model.loadPicks(device: { songs })
        let pick = try #require(h.model.picks.first { $0.id == "t1" })

        await h.model.playFromDevice(pick)
        await settle(h)

        #expect(!h.model.isPlayingWave)
        #expect(h.player.playCalls.last?.first == "t1")
        #expect(Set(h.player.playCalls.last ?? []) == ["t1", "d2", "d3"])
        #expect(requests(h, "seed") == 0)

        h.server.setOffline(false)
        await h.model.loadPicks(device: { songs })
        await settle(h)

        #expect(h.model.picksFallback == nil)
        #expect(h.model.picks.map(\.id) == ["t20", "t25"])
        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.player.playCalls.count == 2)
        #expect(requests(h, "event") == eventsBefore)
        #expect(!h.model.isPlayingWave)
    }

    @Test("без сервера первыми идут песни последней подборки сервера, что есть в телефоне, и после перезапуска")
    func lastServerPicksComeFirst() async {
        let store = Self.makeStore()
        let online = makeHarness(store: store)
        await online.model.loadPicks()
        #expect(online.model.picks.map(\.id) == ["t20", "t25"])

        // Перезапуск: новая модель, то же хранилище.
        let h = makeHarness(store: store)
        h.server.setOffline(true)
        let songs = Self.fixture + [Self.device("t25", artist: "Vibe A", downloaded: false), Self.device("t20", artist: "Vibe B")]
        await h.model.loadPicks(device: { songs })

        #expect(h.model.picksFallback == .unreachable)
        #expect(h.model.picks.prefix(2).map(\.id) == ["t20", "t25"])
        #expect(h.model.picks.count == 20)
    }

    @Test("последняя подборка первой, но по одной песне на исполнителя и не больше лимита")
    func preferredKeepsOneArtist() {
        var rng = WaveSeededRandom(state: 3)
        let songs = Self.fixture + [Self.device("v1", artist: "Vibe"), Self.device("v2", artist: "Vibe")]
        let picks = WaveDevicePicks.picks(from: songs, preferring: ["missing", "v1", "v2"], using: &rng)

        #expect(picks.first?.id == "v1")
        #expect(!picks.contains { $0.id == "v2" })
        #expect(picks.count == 20)
        #expect(Set(picks.map(\.track.artist)).count == picks.count)
    }

    @Test("повторный тап по песне из телефона, которая уже играет: ничего не перезапускается")
    func repeatTapOnPlayingDeviceSongKeepsPlaying() async throws {
        let h = makeHarness()
        h.server.setOffline(true)
        await h.model.loadPicks(device: { Self.fixture })
        let pick = try #require(h.model.picks.first)

        await h.model.playFromDevice(pick)
        #expect(h.player.playCalls.count == 1)
        let queue = h.player.state.queue.map(\.id)

        await h.model.playFromDevice(pick)
        h.player.state.playbackState = .paused
        await h.model.playFromDevice(pick)

        #expect(h.player.playCalls.count == 1)
        #expect(h.player.state.queue.map(\.id) == queue)
        #expect(h.player.state.currentTrack?.id == pick.id)
    }

    @Test("возврат на экран при упавшем /picks: подборка из телефона та же, в том же порядке, без прокрутки")
    func autoRetryKeepsDevicePicksOrder() async {
        let h = makeHarness()
        h.server.setOffline(true)
        await h.model.loadPicks(device: { Self.fixture })
        let shown = h.model.picks.map(\.id)
        let revision = h.model.picksRevision

        await h.model.loadPicks(device: { Self.fixture }, isAutoRetry: true)
        h.clock.now += 31 * 60
        await h.model.loadPicks(device: { Self.fixture }, keepsShown: false, isAutoRetry: true)

        #expect(requests(h, "picks") == 3)
        #expect(h.model.picks.map(\.id) == shown)
        #expect(h.model.picksRevision == revision)
        #expect(h.model.picksPhase == .ready)
        #expect(h.model.picksFallback == .unreachable)
        #expect(h.toast.current == nil)

        // «Другие треки»: новая подборка из телефона и снова сверху.
        await h.model.loadPicks(device: { Self.fixture })
        #expect(h.model.picksRevision == revision + 1)

        // Сервер ответил при возврате: настоящий список.
        h.server.setOffline(false)
        await h.model.loadPicks(device: { Self.fixture }, isAutoRetry: true)
        #expect(h.model.picksFallback == nil)
        #expect(h.model.picks.map(\.id) == ["t20", "t25"])
    }

    @Test("что в телефоне: скачанное и прослушанное с файлом в кэше, звёзды свои, чужой сервер не берётся")
    func loadsWhatIsOnDevice() async throws {
        let container = try ModelContainer.cassette(inMemory: true)
        let serverId = UUID()
        let context = ModelContext(container)
        context.insert(DownloadedTrack(songId: "d1", serverId: serverId, filePath: "d1.mp3", fileSize: 1, mimeType: "audio/mpeg",
                                       title: "Down", artist: "A"))
        context.insert(DownloadedTrack(songId: "x1", serverId: UUID(), filePath: "x1.mp3", fileSize: 1, mimeType: "audio/mpeg",
                                       title: "Other server", artist: "X"))
        context.insert(FavoriteRecord(itemType: .song, itemId: "r1", starredDate: .now, serverId: serverId))
        context.insert(FavoriteRecord(itemType: .album, itemId: "d1", starredDate: .now, serverId: serverId))
        try context.save()

        let stats = StatsService(modelContainer: container)
        for id in ["r1", "r2", "d1", "r1"] {
            await stats.recordPlayback(PlaybackEventDTO(
                trackId: id, trackTitle: "Song \(id)", albumId: nil, albumTitle: nil, artistId: nil, artistName: "B",
                genre: nil, timestamp: .now, durationListened: 60, trackDuration: 200, wasCompleted: true,
                serverId: serverId.uuidString))
        }

        let songs = await WaveDevicePicks.load(modelContainer: container, serverId: serverId, stats: stats,
                                               cache: WaveFakeStreamCache(cached: ["r1", "d1"]))

        #expect(songs.map(\.song.id).sorted() == ["d1", "r1"])
        let d1 = try #require(songs.first { $0.song.id == "d1" })
        let r1 = try #require(songs.first { $0.song.id == "r1" })
        #expect(d1.downloaded && !d1.loved)
        #expect(!r1.downloaded && r1.loved)
        #expect(r1.song.title == "Song r1")
    }

    // MARK: - Свои фразы (FUN-07)

    @Test("«Недавно»: понятая фраза запоминается, свежая первой, повтор без копии, не больше пяти, переживает запуск")
    func recentAsks() async {
        let store = Self.makeStore()
        let h = makeHarness(store: store)
        await h.model.prepare()
        #expect(h.model.recentAsks.isEmpty)

        for (i, text) in ["один", "два", "три", "четыре", "пять", "шесть", "Три"].enumerated() {
            h.server.askCourse = (y: 0.1 + Double(i) / 10, tail: ["t20"])
            #expect(await h.model.ask(text))
        }

        #expect(h.model.recentAsks == ["Три", "шесть", "пять", "четыре", "два"])
        #expect(makeHarness(store: store).model.recentAsks == h.model.recentAsks)
    }

    @Test("«Недавно»: непонятая и неотправленная фразы не запоминаются")
    func recentAsksSkipsFailures() async {
        let h = makeHarness()
        await h.model.prepare()

        #expect(await h.model.ask("бла-бла")) // ответ пришёл, курс тот же
        h.server.setOffline(true)
        #expect(await h.model.ask("злее") == false)

        #expect(h.model.recentAsks.isEmpty)
    }

    @Test("Подсказки под полем: без своих фраз «Например», со своими «Недавно»")
    func suggestionsPreferRecent() {
        var data = WaveFixtures.start
        let examples = WaveSay.make(data, isDragging: false, suggesting: true)
        #expect(examples.label == "Например")
        #expect(!examples.suggestsRecent)

        data.recentAsks = ["злее, но без крика"]
        let recent = WaveSay.make(data, isDragging: false, suggesting: true)
        #expect(recent.label == "Недавно")
        #expect(recent.suggestions == ["злее, но без крика"])
        #expect(recent.suggestsRecent)
    }

    @Test("Длинная фраза в чипе режется по слову")
    func chipTextCutsByWord() {
        #expect(WaveSayView.chipText("тихо, под книгу") == "тихо, под книгу")
        #expect(WaveSayView.chipText("что-нибудь спокойное и длинное, чтобы ехать ночью") == "что-нибудь спокойное и длинное…")
    }
}
