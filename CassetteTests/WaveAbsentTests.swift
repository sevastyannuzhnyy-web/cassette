import Foundation
import Observation
import Testing
@testable import Cassette

/// Сервер без волны (чужой Navidrome) и «Включить волну» снаружи приложения.
@Suite("Сервер без волны")
@MainActor
struct WaveAbsentTests {

    /// Активный сервер, как ServerState: смену видит наблюдение.
    @Observable
    final class ActiveServer { var id: String? = "home" }

    final class Library {
        var songs: [WaveDeviceSong] = []
        var error: Error?
        var calls = 0
    }

    struct Harness {
        let model: WaveModel
        let player: WaveFakePlayer
        let wave: WaveServerStub
        let transport: WaveStubTransport
        let toast: ToastService
        let library: Library
        let active: ActiveServer

        func requests(_ path: String) -> Int { transport.requests.filter { $0.url?.lastPathComponent == path }.count }
        func watch() async {
            model.watchServer()
            await model.availabilityTask?.value
        }
    }

    /// Ответ demo.navidrome.org на /wave/api/v1/state после 302.
    nonisolated static let page = WaveStubTransport.Reply(
        status: 200, body: Data("<!doctype html><html></html>".utf8),
        headers: ["Content-Type": "text/html; charset=utf-8"], url: URL(string: "https://wave.test:8443/nav/app/")!)

    nonisolated private static func makeStore() -> UserDefaults { UserDefaults(suiteName: "WaveAbsentTests-\(UUID().uuidString)")! }

    private static func song(_ id: String, artist: String) -> DisplayableSong {
        WaveTrack(id: id, title: "Song \(id)", artist: artist, album: "Album", albumId: "al-\(id)", coverArt: nil, duration: 200,
                  x: 0.5, y: 0.5, energySource: .audiomuse, isNew: false, why: "").displayableSong
    }

    /// 10 любимых, 10 недавних и 80 случайных, все разных исполнителей.
    private static func librarySongs() -> [WaveDeviceSong] {
        (1...10).map { WaveDeviceSong(song: song("l\($0)", artist: "L\($0)"), loved: true, downloaded: false) }
            + (1...10).map { WaveDeviceSong(song: song("h\($0)", artist: "H\($0)"), loved: false, downloaded: false) }
            + (1...80).map { WaveDeviceSong(song: song("r\($0)", artist: "R\($0)"), loved: false, downloaded: false, random: true) }
    }

    private func makeHarness(failure: WaveStubTransport.Reply? = page, store: UserDefaults = makeStore()) -> Harness {
        let wave = WaveServerStub()
        wave.setFailure(failure)
        let transport = WaveStubTransport { try await wave.handle($0) }
        let player = WaveFakePlayer()
        let toast = ToastService()
        let library = Library()
        library.songs = Self.librarySongs()
        let active = ActiveServer()
        let model = WaveModel(
            client: WaveClient(transport: transport, cacheDirectory: nil, endpoint: { WaveAPIFixtures.endpoint }),
            playerService: player, favoritesService: WaveFakeFavorites(), toastService: toast,
            dislikeUndoWindow: .seconds(3600), serverKey: { active.id },
            librarySongs: {
                library.calls += 1
                if let error = library.error { throw error }
                return library.songs
            },
            recoveryInterval: 0, picksStore: store)
        player.observer = model
        return Harness(model: model, player: player, wave: wave, transport: transport, toast: toast, library: library, active: active)
    }

    // MARK: - Признак

    @Test("страница Navidrome и 404 значат, что волны нет", arguments: [page, .init(status: 404)])
    func absentIsDetected(_ reply: WaveStubTransport.Reply) async {
        let h = makeHarness(failure: reply)
        await h.watch()
        #expect(h.model.isAbsent)
        #expect(!h.model.isAvailable)
        #expect(!h.player.state.isWaveAvailable)
        #expect(!h.player.state.waveGoesNext)
        #expect(h.toast.current == nil)
    }

    @Test("сбой, пароль и чужая страница входа волну не отменяют", arguments: [
        WaveStubTransport.Reply(status: 502), .init(status: 503), .init(status: 401),
        .init(status: 200, body: Data("<html>".utf8), url: URL(string: "https://login.test/")!),
    ])
    func failureIsNotAbsence(_ reply: WaveStubTransport.Reply) async {
        let h = makeHarness(failure: reply)
        await h.watch()
        #expect(!h.model.isAbsent)
        #expect(h.player.state.isWaveAvailable)
    }

    @Test("нет сети: известное о сервере остаётся как было, и после перезапуска тоже")
    func offlineKeepsWhatIsKnown() async {
        let store = Self.makeStore()
        let first = makeHarness(store: store)
        await first.watch()

        let relaunched = makeHarness(store: store)
        relaunched.wave.setOffline(true)
        // До любого ответа: экран не мигает волной, которой нет.
        #expect(relaunched.model.isAbsent)
        await relaunched.watch()
        #expect(relaunched.model.isAbsent)
        #expect(!relaunched.player.state.isWaveAvailable)

        let fresh = makeHarness()
        fresh.wave.setOffline(true)
        await fresh.watch()
        #expect(!fresh.model.isAbsent)
    }

    @Test("волна на сервере появилась: перепроверка возвращает всё сама")
    func waveComesBack() async {
        let h = makeHarness()
        await h.watch()
        await h.model.loadPicks()
        #expect(h.model.picksFallback == .library)

        h.wave.setFailure(nil)
        await h.model.recover()

        #expect(!h.model.isAbsent)
        #expect(h.player.state.isWaveAvailable)
        await h.model.loadPicks()
        #expect(h.model.picksFallback == nil)
        #expect(h.model.picks.map(\.id) == ["t20", "t25"])
    }

    @Test("другой сервер проверяется заново, курс и вайбы прежнего не остаются")
    func serverChangeChecksAgain() async {
        let h = makeHarness(failure: nil)
        await h.watch()
        await h.model.prepare()
        await h.model.loadVibes()
        await h.model.start()
        #expect(h.model.isPlayingWave && h.model.state != nil && !h.model.vibes.isEmpty)

        h.wave.setFailure(Self.page)
        h.active.id = "demo"
        // Наблюдение срабатывает на следующем ходу главного потока.
        while h.model.state != nil { await Task.yield() }
        await h.model.availabilityTask?.value

        #expect(h.model.isAbsent)
        #expect(!h.model.isPlayingWave)
        #expect(h.model.vibes.isEmpty)
        h.active.id = "home"
        #expect(!h.model.isAbsent)
    }

    // MARK: - «Что включить?»

    @Test("подборка из медиатеки: 20 строк, любимое, недавнее и случайное, «другие» новые, вайбов и волны не спрашивает")
    func libraryPicks() async {
        let h = makeHarness()
        await h.watch()
        await h.model.loadPicks()
        await h.model.loadVibes()

        #expect(h.model.picksPhase == .ready)
        #expect(h.model.picksFallback == .library)
        #expect(h.model.picks.count == 20)
        #expect(Set(h.model.picks.map(\.reason)) == ["Любимое", "Недавно играло", ""])
        #expect(h.requests("picks") == 0 && h.requests("vibes") == 0)

        let first = h.model.picks.map(\.id)
        await h.model.loadPicks()
        #expect(h.model.picks.map(\.id) != first)
        // Возврат на экран свою подборку не перемешивает и сервер не дёргает.
        let shown = h.model.picks, calls = h.library.calls
        await h.model.loadPicks(isAutoRetry: true)
        #expect(h.model.picks == shown && h.library.calls == calls)
    }

    @Test("первый запуск: подборка сама узнаёт, что волны нет, и собирается без тоста")
    func firstLoadDiscoversAbsence() async {
        let h = makeHarness()
        await h.model.loadPicks()
        #expect(h.model.isAbsent)
        #expect(h.model.picksFallback == .library && h.model.picks.count == 20)
        #expect(h.toast.current == nil)
    }

    @Test("тап: играет песня, за ней остальные из подборки по порядку, потом медиатека; волне ничего не шлётся")
    func tapPlaysTheRestOfPicks() async throws {
        let h = makeHarness()
        await h.model.loadPicks()
        let ids = h.model.picks.map(\.id)
        try #require(ids.count == 20)

        await h.model.playFromDevice(h.model.picks[3])

        let queue = try #require(h.player.playCalls.last)
        #expect(Array(queue.prefix(20)) == Array(ids[3...] + ids[..<3]))
        #expect(queue.count == 100 && Set(queue).count == 100)
        #expect(h.requests("seed") == 0 && h.requests("event") == 0)
        #expect(!h.model.isPlayingWave)
    }

    @Test("медиатека пустая: пустой список, не ошибка и не «скачанного нет»")
    func emptyLibrary() async {
        let h = makeHarness()
        h.library.songs = []
        await h.model.loadPicks(device: { Issue.record("телефон не нужен"); return [] })
        #expect(h.model.picksPhase == .ready)
        #expect(h.model.picksFallback == .library)
        #expect(h.model.picks.isEmpty)
    }

    @Test("Navidrome не ответил: показанная подборка остаётся, без неё берётся то, что в телефоне")
    func libraryFailure() async {
        let h = makeHarness()
        await h.watch()
        h.library.error = URLError(.notConnectedToInternet)
        let device = [WaveDeviceSong(song: Self.song("d1", artist: "D"), loved: false, downloaded: true)]
        await h.model.loadPicks(device: { device })
        #expect(h.model.picksFallback == .unreachable)
        #expect(h.model.picks.map(\.id) == ["d1"])

        h.library.error = nil
        await h.model.loadPicks(device: { device }, isAutoRetry: true)
        #expect(h.model.picksFallback == .library)
        let shown = h.model.picks
        h.library.error = URLError(.timedOut)
        await h.model.loadPicks(device: { device })
        #expect(h.model.picks == shown)
        #expect(h.toast.current?.message == "Сервер не ответил")
    }

    // MARK: - Обещания волны

    @Test("тап по песне в поиске: играет одна, без тоста и без /seed")
    func searchTapIsQuiet() async {
        let h = makeHarness()
        await h.watch()
        await h.model.play(song: Self.song("x", artist: "X"))
        #expect(h.player.playCalls == [["x"]])
        #expect(h.requests("seed") == 0)
        #expect(h.toast.current == nil)
    }

    @Test("тап раньше первой проверки: сервер ответил страницей, песня играет, тоста нет")
    func searchTapBeforeTheCheck() async {
        let h = makeHarness()
        await h.model.play(song: Self.song("x", artist: "X"))
        await h.model.availabilityTask?.value
        #expect(h.player.state.currentTrack?.id == "x")
        #expect(h.toast.current == nil)
        #expect(h.model.isAbsent && !h.model.isPlayingWave)
    }

    @Test("очередь кончилась: волны после неё нет и тоста нет")
    func nothingAfterQueue() async {
        let h = makeHarness()
        await h.watch()
        let last = Self.song("x", artist: "X")
        h.player.state.queue = [last]
        #expect(await h.model.continueAfterQueue(from: last) == .unavailable)
        #expect(h.toast.current == nil)
    }

    @Test("виджет: подборка медиатеки, экран не тронут; с волной подборка волны")
    func widgetPicks() async throws {
        let h = makeHarness()
        #expect(try await h.model.widgetPicks().count == 20)
        #expect(h.model.picks.isEmpty && h.model.picksPhase == .idle)

        let home = makeHarness(failure: nil)
        #expect(try await home.model.widgetPicks().map(\.id) == ["t20", "t25"])
        #expect(home.library.calls == 0)

        let broken = makeHarness(failure: .init(status: 502))
        await #expect(throws: WaveClientError.server(status: 502)) { try await broken.model.widgetPicks() }
        #expect(broken.library.calls == 0)
    }

    @Test("тап в виджете по песне не из подборки: она первая, дальше медиатека; без ответа играет одна")
    func widgetTapOutsidePicks() async throws {
        let h = makeHarness()
        try await h.model.playFromLibrary(startingWith: Self.song("x", artist: "X"))
        #expect(h.player.playCalls.last?.first == "x")
        #expect(h.player.playCalls.last?.count == 101)
        h.library.error = URLError(.timedOut)
        try await h.model.playFromLibrary(startingWith: Self.song("y", artist: "Y"))
        #expect(h.player.playCalls.last == ["y"])
    }

    // MARK: - «Включить волну» снаружи (FUN-02)

    @Test("волна есть: включает, второй раз ставит на паузу, третий снимает")
    func outsideTogglesWave() async throws {
        let h = makeHarness(failure: nil)
        try await h.model.toggleFromOutside(isOnline: true)
        #expect(h.model.isPlayingWave)
        #expect(h.player.state.playbackState == .playing)
        try await h.model.toggleFromOutside(isOnline: true)
        #expect(h.player.state.playbackState == .paused)
        try await h.model.toggleFromOutside(isOnline: true)
        #expect(h.player.state.playbackState == .playing)
        #expect(h.player.playCalls.count == 1)
    }

    @Test("волны на сервере нет: включает подборку, второй раз ставит её на паузу; другая музыка подборку не держит")
    func outsidePlaysLibrary() async throws {
        let h = makeHarness()
        try await h.model.toggleFromOutside(isOnline: true)
        #expect(h.player.playCalls.map(\.count) == [100])
        try await h.model.toggleFromOutside(isOnline: true)
        #expect(h.player.state.playbackState == .paused && h.player.playCalls.count == 1)

        try await h.player.play(tracks: [Self.song("x", artist: "X")], startIndex: 0)
        try await h.model.toggleFromOutside(isOnline: true)
        #expect(h.player.playCalls.count == 3)
    }

    @Test("«Включи волну» словами: играющую волну и подборку не останавливает, с паузы снимает")
    func spokenStartKeepsPlaying() async throws {
        for h in [makeHarness(failure: nil), makeHarness()] {
            for _ in 0..<2 {
                try await h.model.toggleFromOutside(isOnline: true, onlyStarts: true)
                #expect(h.player.state.playbackState == .playing)
            }
            await h.player.togglePlayPause()
            #expect(h.player.state.playbackState == .paused)
            try await h.model.toggleFromOutside(isOnline: true, onlyStarts: true)
            #expect(h.player.state.playbackState == .playing)
            #expect(h.player.playCalls.count == 1)
        }
    }

    @Test("не вышло: ответ словами по причине")
    func outsideErrors() async {
        let noServer = makeHarness()
        noServer.active.id = nil
        await #expect(throws: WaveIntentError.noServer) { try await noServer.model.toggleFromOutside(isOnline: true) }

        let down = makeHarness(failure: .init(status: 502))
        await #expect(throws: WaveIntentError.waveSilent) { try await down.model.toggleFromOutside(isOnline: true) }
        await #expect(throws: WaveIntentError.offline) { try await down.model.toggleFromOutside(isOnline: false) }

        let password = makeHarness(failure: .init(status: 401))
        await #expect(throws: WaveIntentError.password) { try await password.model.toggleFromOutside(isOnline: true) }

        let empty = makeHarness()
        empty.library.songs = []
        await #expect(throws: WaveIntentError.emptyLibrary) { try await empty.model.toggleFromOutside(isOnline: true) }
        empty.library.error = URLError(.timedOut)
        await #expect(throws: WaveIntentError.serverSilent) { try await empty.model.toggleFromOutside(isOnline: true) }
    }
}
