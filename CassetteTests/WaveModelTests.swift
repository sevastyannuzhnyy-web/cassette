import Foundation
import SwiftSonic
import Testing
import SwiftUI
@testable import Cassette

// MARK: - Fakes

/// Плеер с настоящим PlayerState и простой семантикой очереди.
@MainActor
final class WaveFakePlayer: PlayerServiceProtocol {
    let state = PlayerState()
    /// Кому сообщать о промежуточном состоянии смены трека, как это сделал бы наблюдатель.
    weak var observer: WaveModel?
    var playCalls: [[String]] = []
    var playError: Error?
    /// Пока ставилась очередь, включили эту: как PlayerService, обогнанный play возвращается без ошибки.
    var overtakenBy: [DisplayableSong]?
    /// «Дальше» без сети: плеер не смог переключить.
    var skipError: Error?
    var wavePlayingCalls: [Bool] = []
    /// Срабатывает один раз перед appendToQueue: человек правит очередь, пока волна ждёт плеер.
    var beforeAppend: (@MainActor () async -> Void)?

    func play(tracks: [DisplayableSong], startIndex: Int) async throws {
        if let playError { throw playError }
        playCalls.append(tracks.map(\.id))
        if let other = overtakenBy {
            overtakenBy = nil
            state.queue = other
            return move(to: 0)
        }
        state.queue = tracks
        state.currentRadio = nil
        move(to: startIndex)
    }

    func skipToNext() async throws {
        if let skipError { throw skipError }
        guard state.currentIndex + 1 < state.queue.count else { return }
        move(to: state.currentIndex + 1)
    }

    func appendToQueue(_ tracks: [DisplayableSong]) async {
        if let hook = beforeAppend {
            beforeAppend = nil
            await hook()
        }
        state.queue.append(contentsOf: tracks)
    }

    func removeFromQueue(at index: Int) async {
        guard state.queue.indices.contains(index), index != state.currentIndex else { return }
        state.queue.remove(at: index)
        if index < state.currentIndex { state.currentIndex -= 1 }
    }

    func setWavePlaying(_ playing: Bool) async { wavePlayingCalls.append(playing) }

    /// Как PlayerService: сначала индекс, а трек, длительность и позиция только после resolve.
    private func move(to index: Int) {
        beginMove(to: index)
        observer?.playerStateDidChange()
        finishMove()
        observer?.playerStateDidChange()
    }

    func beginMove(to index: Int) {
        state.currentIndex = index
        state.playbackState = .loading
    }

    func finishMove() {
        let track = state.queue[state.currentIndex]
        state.currentTrack = track
        state.duration = track.duration
        state.position = 0
        state.playbackState = .playing
    }

    var upcomingIds: [String] { state.queue.dropFirst(state.currentIndex + 1).map(\.id) }

    func playShuffled(tracks: [DisplayableSong]) async throws {}
    func resume() async { state.playbackState = .playing }
    func pause() async {}
    func stop() async {}
    /// Как PlayerService.skipToPrevious: до трёх секунд на предыдущий трек, после — сначала.
    func skipToPrevious() async throws {
        if case .play(let index) = PlayerService.previousStep(index: state.currentIndex, position: state.position) {
            move(to: index)
        } else {
            state.position = 0
        }
    }
    func skipToPreviousTrack() async throws {
        if case .play(let index) = PlayerService.previousStep(index: state.currentIndex, position: state.position, alwaysTrack: true) {
            move(to: index)
        } else {
            state.position = 0
        }
    }
    func seek(to position: TimeInterval) async { state.position = position }
    func setRepeatMode(_ mode: RepeatMode) async { state.repeatMode = mode }
    func toggleShuffle() async {}
    /// Как PlayerService: «Включить следующим» сразу за играющей, «Добавить в очередь» в конец.
    func playNext(_ song: DisplayableSong) async { await playNext([song]) }
    func playNext(_ songs: [DisplayableSong]) async { await insertNext(songs) }
    func insertNext(_ songs: [DisplayableSong]) async {
        state.queue.insert(contentsOf: songs, at: min(state.currentIndex + 1, state.queue.count))
        observer?.playerStateDidChange()
    }
    func addToQueue(_ song: DisplayableSong) async { await addToQueue([song]) }
    func addToQueue(_ songs: [DisplayableSong]) async {
        state.queue.append(contentsOf: songs)
        observer?.playerStateDidChange()
    }
    func moveInQueue(fromIndex: Int, toIndex: Int) async {}
    func restoreSession() async {}
    func handleNetworkRestored() async {}
    func playRadio(_ station: InternetRadioStation) async throws {}
    func playSmartShuffle() async throws {}
    func toggleSmartShuffle() async throws {}
    func playInstantMix(from seed: InstantMixSeed, startingWith seedTrack: DisplayableSong?) async throws {}
    func appendInstantMix(from seed: InstantMixSeed, behind seedTrack: DisplayableSong) async {}
    func setContinuesWithWave(_ enabled: Bool) async {}
    func setVolume(_ volume: Float) async {}
    func togglePlayPause() async {
        state.playbackState = state.playbackState == .playing ? .paused : .playing
    }
    func saveCurrentPosition() async {}
    func replayGainSettingsDidChange() async {}
    func crossfadeSettingsDidChange() async {}
    nonisolated func stopAudioEngineSync() {}
}

@MainActor
final class WaveFakeFavorites: FavoritesServiceProtocol {
    var starred: Set<String> = []
    var calls: [String] = []
    /// Держит первую звезду в пути до сервера.
    var gate: WaveGate?
    /// Как FavoritesService: каждое изменение звезды объявляется уведомлением.
    func star(itemType: FavoriteType, itemId: String) async throws {
        calls.append("star:\(itemId)")
        await gate?.pass()
        starred.insert(itemId)
        NotificationCenter.default.post(name: .cassetteFavoriteDidChange, object: nil)
    }
    func unstar(itemType: FavoriteType, itemId: String) async throws {
        calls.append("unstar:\(itemId)")
        starred.remove(itemId)
        NotificationCenter.default.post(name: .cassetteFavoriteDidChange, object: nil)
    }
    func syncFromServer() async throws {}
    func isFavorite(itemType: FavoriteType, itemId: String) -> Bool { starred.contains(itemId) }
}

/// Задерживает первый ответ до open(); arrived() ждёт, пока запрос дошёл до заглушки.
nonisolated final class WaveGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var hasArrived = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var arrivalWaiters: [CheckedContinuation<Void, Never>] = []

    /// Держит только первый запрос: следующие проходят сразу, чтобы сломанный код падал, а не вис.
    func pass() async {
        let (isFirst, arrivals) = lock.withLock {
            let first = !hasArrived
            hasArrived = true
            defer { arrivalWaiters = [] }
            return (first, arrivalWaiters)
        }
        arrivals.forEach { $0.resume() }
        guard isFirst else { return }
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock {
                if isOpen { return true }
                waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func arrived() async {
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock {
                if hasArrived { return true }
                arrivalWaiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func open() {
        let pending = lock.withLock {
            isOpen = true
            defer { waiters = [] }
            return waiters
        }
        pending.forEach { $0.resume() }
    }
}

/// Сервер волны в памяти: queue = 10 треков каталога с головы, события двигают голову.
@MainActor
final class WaveServerStub {
    private let lock = NSLock()
    private let catalog = (1...40).map { "t\($0)" }
    private var head = 0
    private var courseX = 0.55
    private var courseY = 0.5
    private var tune = WaveTune(flow: 0.3)
    private var answer: String?
    private var log: [String] = []
    private var gates: [String: WaveGate] = [:]
    private var failure: WaveStubTransport.Reply?
    private var failsOnce = false
    private var isOffline = false
    /// Песни, которых волна ещё не знает: /seed отвечает 400.
    var unknownSeeds: Set<String> = []
    /// Ответ на /ask ставит новую голову очереди (сервер собрал её под новый курс).
    var askHead: Int?
    /// Ответ на /ask поворачивает курс (энергия y) и собирает хвост за играющей из этих песен;
    /// queue[0] остаётся играющей, как у сервера. Следующее событие возвращает обычную очередь.
    var askCourse: (y: Double, tail: [String])?
    private var tailOverride: [String]?
    /// started трека, который сервер уже выкинул из очереди, возвращает его в голову (так сервер
    /// работает с починки «Назад»); false — прежний сервер, голова остаётся.
    var startedMovesBack = true
    /// Исполнитель и название по id: одна запись под двумя id (Apple и Яндекс).
    var songs: [String: (artist: String, title: String)] = [:]
    /// Ответ GET /hidden.
    var hiddenList = WaveHiddenList(songs: [], artists: [])
    /// Выбранный вайб (POST /vibe): голова очереди его первый трек t30.
    private var vibe: WaveVibeRef?

    var events: [String] { lock.withLock { log } }
    var queueIds: [String] { lock.withLock { ids } }
    private var ids: [String] { tailOverride.map { [catalog[head]] + $0 } ?? Array(catalog[head..<(head + 10)]) }

    func gate(_ path: String) -> WaveGate {
        let gate = WaveGate()
        lock.withLock { gates[path] = gate }
        return gate
    }
    func setOffline(_ offline: Bool) { lock.withLock { isOffline = offline } }
    /// `once`: упал один запрос, следующий пройдёт.
    func setFailure(_ reply: WaveStubTransport.Reply?, once: Bool = false) { lock.withLock { failure = reply; failsOnce = once } }

    func handle(_ request: URLRequest) async throws -> WaveStubTransport.Reply {
        let path = request.url!.lastPathComponent
        if let gate = lock.withLock({ gates[path] }) { await gate.pass() }
        let body = WaveAPIFixtures.bodyJSON(request)
        return try lock.withLock {
            if isOffline { throw URLError(.notConnectedToInternet) }
            if let failure {
                if failsOnce { self.failure = nil }
                return failure
            }
            switch path {
            case "map": return WaveAPIFixtures.ok(WaveAPIFixtures.map)
            case "picks":
                log.append("picks:\(WaveAPIFixtures.query(request)["hour"] ?? "")")
                let picks = ["t20", "t25"].map { WavePick(track: WaveAPIFixtures.track($0), reason: "Любимое", loved: true) }
                return WaveAPIFixtures.ok(WavePicks(picks: picks))
            case "seed":
                let id = body["id"] ?? ""
                log.append("seed:\(id)")
                if unknownSeeds.contains(id) { return WaveStubTransport.Reply(status: 400, body: Data(#"{"error": "unknown"}"#.utf8)) }
                if let index = catalog.firstIndex(of: id) { head = index }
                tailOverride = nil
                vibe = nil
            case "vibes":
                log.append("vibes")
                return WaveAPIFixtures.ok(WaveVibes(vibes: [
                    WaveVibe(id: "metal", title: "Металл", count: 448, artists: ["Metallica"], covers: ["c1"]),
                    WaveVibe(id: "pubrock", title: "Пабный рок", count: 601, artists: ["Eagles"], covers: []),
                ], current: vibe?.id))
            case "vibe":
                let id = body["id"] ?? ""
                log.append("vibe:\(id)")
                head = 29
                tailOverride = nil
                vibe = WaveVibeRef(id: id, title: id == "metal" ? "Металл" : id)
            case "nudge": courseY += 0.15
            case "course":
                courseX = Double(body["x"] ?? "") ?? courseX
                courseY = Double(body["y"] ?? "") ?? courseY
            case "reset": (courseX, courseY) = (0.55, 0.5)
            case "tune":
                tune = WaveTune(flow: Double(body["flow"] ?? "") ?? tune.flow)
            case "ask":
                answer = "Понял: \(body["text"] ?? "")"
                if let askHead { head = askHead }
                if let askCourse { courseY = askCourse.y; tailOverride = askCourse.tail }
            case "event":
                let id = body["id"] ?? "", type = body["type"] ?? ""
                log.append("\(type):\(id)" + (body["days"].map { ":\($0)" } ?? ""))
                tailOverride = nil
                if type == "started", let index = catalog.firstIndex(of: id), startedMovesBack || index >= head {
                    head = index
                } else if ["finished", "skipped", "disliked"].contains(type), catalog[head] == id {
                    head += 1
                }
            case "unhide":
                log.append("unhide:\(body["id"] ?? body["artist"] ?? "")")
            case "hidden":
                log.append("hidden-list")
                return WaveAPIFixtures.ok(hiddenList)
            default: break
            }
            let base = WaveAPIFixtures.state(ids, x: courseX, y: courseY, answer: answer)
            let queue = base.queue.map { t in
                songs[t.id].map {
                    WaveTrack(id: t.id, title: $0.title, artist: $0.artist, album: t.album, albumId: t.albumId, coverArt: t.coverArt,
                              duration: t.duration, x: t.x, y: t.y, energySource: t.energySource, isNew: t.isNew, why: t.why)
                } ?? t
            }
            let state = WaveState(course: base.course, isDefault: base.isDefault, queue: queue, history: base.history,
                                  answer: base.answer, answerTrackIds: base.answerTrackIds, tune: tune, vibe: vibe)
            return WaveAPIFixtures.ok(state)
        }
    }
}

// MARK: - Tests

@Suite("Wave model")
@MainActor
struct WaveModelTests {

    struct Harness {
        let model: WaveModel
        let player: WaveFakePlayer
        let server: WaveServerStub
        let favorites: WaveFakeFavorites
        let transport: WaveStubTransport
        let toast: ToastService
    }

    /// Часы автоповтора: время двигает тест, реальные часы не ждём.
    final class Clock { var now = Date(timeIntervalSince1970: 0) }

    /// Окно «Вернуть» по умолчанию не закрывается само: «Не нравится» уходит только по commitPendingDislike.
    private func makeHarness(dislikeUndoWindow: Duration = .seconds(3600),
                             libraryReachable: (@MainActor () async -> Bool)? = nil,
                             clock: Clock? = nil) -> Harness {
        let clock = clock ?? Clock()
        let server = WaveServerStub()
        let transport = WaveStubTransport { try await server.handle($0) }
        let client = WaveClient(transport: transport, cacheDirectory: nil, endpoint: { WaveAPIFixtures.endpoint })
        let player = WaveFakePlayer()
        let favorites = WaveFakeFavorites()
        let toast = ToastService()
        let model = WaveModel(client: client, playerService: player, favoritesService: favorites, toastService: toast,
                              dislikeUndoWindow: dislikeUndoWindow,
                              libraryReachable: libraryReachable, recoveryInterval: 10, now: { clock.now },
                              picksStore: UserDefaults(suiteName: "WaveModelTests-\(UUID().uuidString)")!)
        player.observer = model
        return Harness(model: model, player: player, server: server, favorites: favorites, transport: transport,
                       toast: toast)
    }

    /// Сдвиг плеера + разбор синхронизации, как это сделал бы наблюдатель.
    private func settle(_ h: Harness) async {
        h.model.playerStateDidChange()
        await h.model.eventTask?.value
        await h.model.tailTask?.value
    }

    @Test("start: ready, plays the wave queue, tells the player it is a wave, reports started")
    func startPlaysQueue() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        #expect(h.model.phase == .ready)
        #expect(h.model.isPlayingWave)
        #expect(h.player.playCalls == [(1...10).map { "t\($0)" }])
        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.player.wavePlayingCalls == [true])
        #expect(h.server.events == ["started:t1"])
        #expect(h.model.map == WaveAPIFixtures.map)
        #expect(h.model.current?.id == "t1")
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("курс повернули, пока волна не играла: она начинается с новой стороны, а не со старой песни")
    func startAfterTurnSkipsTheOldSong() async {
        let h = makeHarness()
        await h.model.nudge(.right)
        let queue = h.server.queueIds
        await h.model.start(afterTurn: true)
        await settle(h)

        #expect(h.model.isPlayingWave)
        #expect(h.player.state.currentTrack?.id == queue[1])
        #expect(!h.player.playCalls.joined().contains(queue[0]))
        #expect(h.server.events == ["started:\(queue[1])"])
        #expect(!h.player.upcomingIds.isEmpty && !h.player.upcomingIds.contains(queue[0]))
    }

    @Test("поворот на «Что включить?» включает волну, только если сервер его принял и за это время не включили другое",
          arguments: ["принят", "отказ", "включили другое"])
    func turnStartsTheWaveOnlyWhenAccepted(answer: String) async throws {
        let h = makeHarness()
        let container = try AppContainer(inMemory: true)
        let actions = WaveWiring(container: container, model: h.model, toasts: nil, startsOnSteer: true).actions
        let gate = h.server.gate("ask")
        let turn = Task { await actions.ask("пободрее") }
        await gate.arrived()
        if answer == "отказ" { h.server.setFailure(.init(status: 500), once: true) }
        if answer == "включили другое" { container.playerState.queue = [WaveAPIFixtures.track("album1").displayableSong] }
        gate.open()

        #expect(await turn.value == (answer != "отказ"))
        // После отказа волна старого курса не включается, хотя сервер уже снова отвечает.
        #expect(h.model.isPlayingWave == (answer == "принят"))
    }

    @Test("пока сервер отвечал на «Включить волну», включили альбом: он играет дальше; поднятая с запуска очередь не мешает",
          arguments: [PlaybackState.playing, .paused])
    func albumStartedWhileStateLoads(playback: PlaybackState) async throws {
        let h = makeHarness()
        let gate = h.server.gate("state")
        let start = Task { await h.model.start() }
        await gate.arrived()
        h.player.state.queue = [WaveAPIFixtures.track("album1").displayableSong]
        h.player.state.playbackState = playback
        gate.open()
        await start.value

        #expect(h.model.isPlayingWave == (playback == .paused))
        #expect(h.player.playCalls.isEmpty == (playback == .playing))
        #expect(h.toast.current == nil)
    }

    @Test("пока волна вставала в плеер, включили другую песню: волна не её, ошибки и тоста нет",
          arguments: ["start", "pick", "vibe"], [false, true])
    func overtakenStartIsNotWave(entry: String, wasPlaying: Bool) async throws {
        let h = makeHarness()
        await h.model.loadPicks()
        await h.model.loadVibes()
        if wasPlaying {
            await h.model.play(pick: h.model.picks[1])
            await settle(h)
            if entry == "start" { return }   // играющую волну «Включить» не перезапускает
        }
        h.player.overtakenBy = [WaveAPIFixtures.track("album1").displayableSong]
        switch entry {
        case "pick": await h.model.play(pick: h.model.picks[0])
        case "vibe": await h.model.play(vibe: try #require(h.model.vibes.first))
        default: await h.model.start()
        }
        await settle(h)

        #expect(!h.model.isPlayingWave)
        #expect(h.player.wavePlayingCalls.last == false)
        #expect(h.player.state.queue.map(\.id) == ["album1"])
        #expect(h.toast.current == nil)
        #expect(h.model.phase == .ready || h.model.phase == .idle)
        #expect(!h.server.events.contains("started:album1"))
        #expect(!h.server.events.contains("seed:t20"))
    }

    @Test("песня, добавленная, пока волна вставала в плеер, своя и остаётся следующей")
    func songAddedDuringStartStays() async {
        let h = makeHarness()
        var queue = h.server.queueIds.map { WaveAPIFixtures.track($0).displayableSong }
        queue.insert(WaveAPIFixtures.track("mine-a").displayableSong, at: 1)
        h.player.overtakenBy = queue
        await h.model.start()
        await settle(h)
        #expect(h.model.isPlayingWave)
        #expect(h.model.userQueued == ["mine-a"])
        await h.model.nudge(.up)
        await settle(h)
        #expect(h.player.upcomingIds.first == "mine-a")
    }

    @Test("старт волны снимает повтор: со «одной песней» волна стояла бы на первой")
    func startTurnsRepeatOff() async {
        let h = makeHarness()
        h.player.state.repeatMode = .one
        await h.model.start()
        await settle(h)

        #expect(h.player.state.repeatMode == .off)
    }

    @Test("одна песня под двумя id (Car-Man и Кар-Мэн) не играет следом и не стоит в «Дальше»")
    func sameSongUnderTwoIdsIsNotQueued() async throws {
        let h = makeHarness()
        h.server.songs = ["t1": ("Car-Man", "Чио-Чио-сан"), "t2": ("Кар-Мэн", "Чио-Чио-сан"),
                          "t4": ("Kino", "Лето"), "t5": ("КИНО", "Кончится лето")]
        await h.model.start()
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.player.upcomingIds == ["t3", "t4", "t6", "t7", "t8", "t9", "t10"])
        #expect(h.model.upNext.map(\.id) == ["t3", "t4", "t6", "t7", "t8", "t9", "t10"])

        try await h.player.skipToNext()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t3")
        #expect(!h.server.events.contains("started:t2"))
    }

    @Test("«Что включить?»: подборка под час суток, тап играет трек сразу, волна идёт от него")
    func playPickFromIdle() async {
        let h = makeHarness()
        await h.model.loadPicks()
        let hour = Calendar.current.component(.hour, from: Date(timeIntervalSince1970: 0))
        #expect(h.model.picksPhase == .ready)
        #expect(h.model.picks.map(\.id) == ["t20", "t25"])
        #expect(h.server.events == ["picks:\(hour)"])

        await h.model.play(pick: h.model.picks[0])
        await settle(h)

        #expect(h.player.playCalls.first == ["t20"])
        #expect(h.player.state.currentTrack?.id == "t20")
        #expect(h.model.isPlayingWave)
        #expect(h.model.phase == .ready)
        #expect(h.model.current?.id == "t20")
        #expect(h.server.events.contains("seed:t20"))
        #expect(h.server.events.contains("started:t20"))
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("тап по треку подборки: подпись «от «…»» сразу, до ответа /seed")
    func playPickLabelBeforeSeedReply() async {
        let h = makeHarness()
        await h.model.loadPicks()
        let pick = h.model.picks[0]
        let gate = h.server.gate("seed")

        let play = Task { await h.model.play(pick: pick) }
        await gate.arrived()
        #expect(h.model.pendingCourse?.label == "от «\(pick.track.title)»")

        gate.open()
        await play.value
        #expect(h.model.pendingCourse == nil)
    }

    @Test("вайб: тап включает его первый трек сразу, волна помнит вайб")
    func playVibeFromIdle() async {
        let h = makeHarness()
        await h.model.loadVibes()
        #expect(h.model.vibes.map(\.id) == ["metal", "pubrock"])

        await h.model.play(vibe: h.model.vibes[0])
        await settle(h)

        #expect(h.player.playCalls.first?.first == "t30")
        #expect(h.player.state.currentTrack?.id == "t30")
        #expect(h.model.isPlayingWave)
        #expect(h.model.phase == .ready)
        #expect(h.model.state?.vibe?.id == "metal")
        #expect(h.model.currentVibeId == "metal")
        #expect(h.server.events.contains("vibe:metal"))
        #expect(h.server.events.contains("started:t30"))
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("вайбы не пришли: лист узнаёт об ошибке, повтор её снимает")
    func vibesFailureIsShownAndCleared() async {
        let h = makeHarness()
        h.server.setFailure(.init(status: 502))
        await h.model.loadVibes()
        #expect(h.model.vibesFailed)
        #expect(h.model.vibes.isEmpty)

        h.server.setFailure(nil)
        await h.model.loadVibes()
        #expect(!h.model.vibesFailed)
        #expect(!h.model.vibes.isEmpty)
    }

    @Test("вайб: до ответа подпись и ожидание на нём, второй тап не шлёт второй /vibe")
    func playVibePendingUntilReply() async {
        let h = makeHarness()
        await h.model.loadVibes()
        let gate = h.server.gate("vibe")

        let play = Task { await h.model.play(vibe: h.model.vibes[0]) }
        await gate.arrived()
        #expect(h.model.pendingVibeId == "metal")
        #expect(h.model.currentVibeId == "metal")
        #expect(h.model.pendingCourse?.label == "Металл")
        await h.model.play(vibe: h.model.vibes[1])

        gate.open()
        await play.value
        #expect(h.model.pendingVibeId == nil)
        #expect(h.model.pendingCourse == nil)
        #expect(h.server.events.filter { $0.hasPrefix("vibe:") } == ["vibe:metal"])
    }

    @Test("вайб: сервер не включил — тост, плеер не трогаем, ожидание снято")
    func playVibeFailure() async {
        let h = makeHarness()
        await h.model.loadVibes()
        h.server.setFailure(.init(status: 400, body: Data(#"{"error": "id: в этом вайбе нечего играть"}"#.utf8)))

        await h.model.play(vibe: h.model.vibes[0])

        #expect(h.player.playCalls.isEmpty)
        #expect(!h.model.isPlayingWave)
        #expect(h.model.pendingVibeId == nil)
        #expect(h.toast.current?.message == "Не удалось включить «Металл»")
    }

    @Test("тап по треку подборки посреди волны: волна не выключается, очередь от нового трека")
    func playPickMidWave() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.loadPicks()

        await h.model.play(pick: h.model.picks[1])
        await settle(h)

        #expect(h.player.playCalls.count == 2)
        #expect(h.player.state.currentTrack?.id == "t25")
        #expect(h.model.isPlayingWave)
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("подборка без сервера: ошибка с текстом, повтор приносит список")
    func picksFailure() async {
        let h = makeHarness()
        h.server.setOffline(true)
        await h.model.loadPicks()
        #expect(h.model.picksPhase == .failed(WaveModel.unavailableMessage))
        #expect(h.model.picks.isEmpty)

        h.server.setOffline(false)
        await h.model.loadPicks()
        #expect(h.model.picksPhase == .ready)
        #expect(h.model.picks.count == 2)
    }

    @Test("WaveTrack becomes a playable song with cover fallback to the album")
    func displayableSong() {
        let song = WaveAPIFixtures.track("x", duration: 123).displayableSong
        #expect(song.id == "x")
        #expect(song.albumId == "al-x")
        #expect(song.albumName == "Album")
        #expect(song.coverArtId == "al-x")
        #expect(song.duration == 123)
        #expect(song.artistId == nil && song.genre == nil)

        var known = WaveAPIFixtures.track("x")
        known.artistId = "ar1"
        known.songGenre = "Rock"
        #expect(known.displayableSong.artistId == "ar1" && known.displayableSong.genre == "Rock")
    }

    @Test("track change near the end is finished, earlier is skipped; tail follows the server")
    func finishedVersusSkipped() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        h.player.state.position = 199   // duration 200
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)

        h.player.state.position = 20
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)

        #expect(h.server.events == ["started:t1", "finished:t1", "started:t2", "skipped:t2", "started:t3"])
        #expect(h.player.state.currentTrack?.id == "t3")
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
        #expect(h.model.current?.id == "t3")
        #expect(h.player.playCalls.count == 1)
    }

    @Test("leaving the wave drops a late response and stops events")
    func lateResponseAfterLeavingIsDropped() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let gate = h.server.gate("nudge")

        let nudge = Task { await h.model.nudge(.up) }
        await gate.arrived()
        let album = (1...3).map { WaveAPIFixtures.track("album\($0)").displayableSong }
        try await h.player.play(tracks: album, startIndex: 0)
        await settle(h)
        #expect(!h.model.isPlayingWave)

        gate.open()
        await nudge.value
        await h.model.tailTask?.value

        #expect(h.model.state?.course.y == 0.5)
        #expect(h.player.state.queue.map(\.id) == ["album1", "album2", "album3"])
        #expect(h.player.wavePlayingCalls == [true, false])

        try await h.player.skipToNext()
        await settle(h)
        #expect(h.server.events == ["started:t1"])
    }

    @Test("an older action's response is dropped once a newer action was made")
    func olderActionResponseIsDropped() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let gate = h.server.gate("ask")

        let ask = Task { await h.model.ask("злое") }
        await gate.arrived()
        await h.model.reset()
        gate.open()
        _ = await ask.value

        #expect(h.model.state?.answer == nil)
    }

    @Test("network failure → failed, retry recovers and plays")
    func networkFailureAndRetry() async {
        let h = makeHarness()
        h.server.setOffline(true)
        await h.model.start()
        #expect(h.model.phase == .failed(WaveModel.unavailableMessage))
        #expect(h.player.playCalls.isEmpty)

        h.server.setOffline(false)
        await h.model.retry()
        await settle(h)
        #expect(h.model.phase == .ready)
        #expect(h.player.playCalls.count == 1)
        #expect(h.model.isPlayingWave)
    }

    @Test("автоповтор: волна в ошибке оживает, но сама не включается — экран возвращается к «Включить волну»")
    func recoverDoesNotStartPlaying() async {
        let h = makeHarness()
        h.server.setOffline(true)
        await h.model.start()
        #expect(h.model.phase == .failed(WaveModel.unavailableMessage))

        h.server.setOffline(false)
        await h.model.recover()
        #expect(h.model.phase == .idle)
        #expect(h.model.current?.id == "t1")
        #expect(h.model.map == WaveAPIFixtures.map)
        #expect(h.player.playCalls.isEmpty)
        #expect(!h.model.isPlayingWave)
        #expect(h.server.events.isEmpty)
    }

    @Test("автоповтор посреди игры: тот же трек, хвост от сервера, плеер не перезапускается")
    func recoverMidWaveContinues() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.server.setFailure(.init(status: 401))
        await h.model.nudge(.up)
        #expect(h.model.phase == .failed(WaveModel.authFailedMessage))

        h.server.setFailure(nil)
        await h.model.recover()
        #expect(h.model.phase == .ready)
        #expect(h.player.playCalls.count == 1)
        #expect(h.player.state.currentTrack?.id == "t1")
    }

    @Test("автоповтор не чаще раза в интервал: повтор раньше срока не идёт к серверу")
    func recoverRespectsInterval() async {
        let clock = Clock()
        let h = makeHarness(clock: clock)
        h.server.setOffline(true)
        await h.model.start()
        let stateRequests = { h.transport.requests.filter { $0.url?.lastPathComponent == "state" }.count }
        #expect(stateRequests() == 1)

        await h.model.recover()
        #expect(stateRequests() == 2)
        #expect(h.model.phase == .failed(WaveModel.unavailableMessage))

        clock.now += 9
        await h.model.recover()
        #expect(stateRequests() == 2)

        clock.now += 1
        h.server.setOffline(false)
        await h.model.recover()
        #expect(stateRequests() == 3)
        #expect(h.model.phase == .idle)
    }

    @Test("prepare без сервера: курс и карта подтягиваются автоповтором, ничего не играет")
    func prepareFailureIsRecovered() async {
        let h = makeHarness()
        h.server.setOffline(true)
        await h.model.prepare()
        #expect(h.model.prepareFailed)
        #expect(h.model.state == nil)
        #expect(h.model.phase == .idle)

        h.server.setOffline(false)
        await h.model.recover()
        #expect(!h.model.prepareFailed)
        #expect(h.model.current?.id == "t1")
        #expect(h.model.map == WaveAPIFixtures.map)
        #expect(h.model.phase == .idle)
        #expect(h.player.playCalls.isEmpty)
        #expect(h.server.events.isEmpty)
    }

    @Test("волну включили из меню песни до загрузки карты: карта приходит, когда откроют экран, и автоповтором")
    func mapArrivesAfterWaveFromSong() async {
        let h = makeHarness()
        _ = await h.model.playWave(from: WaveAPIFixtures.track("t20").displayableSong)
        await settle(h)
        #expect(h.model.map == nil)

        h.server.setOffline(true)
        await h.model.prepare()
        #expect(h.model.prepareFailed)
        h.server.setOffline(false)
        await h.model.recover()

        #expect(h.model.map == WaveAPIFixtures.map)
        #expect(!h.model.prepareFailed)
        #expect(h.model.phase == .ready)
        #expect(h.model.current?.id == "t20")
        #expect(h.player.playCalls == [["t20"]])
        let before = h.transport.requests.count
        await h.model.prepare()
        #expect(h.transport.requests.count == before)
    }

    @Test("автоповтор без ошибки не трогает сервер")
    func recoverIdleIsQuiet() async {
        let h = makeHarness()
        await h.model.recover()
        await h.model.start()
        await settle(h)
        let before = h.transport.requests.count
        await h.model.recover()
        #expect(h.transport.requests.count == before)
        #expect(h.model.phase == .ready)
    }

    @Test("волна в ошибке: «Перемешать медиатеку», только если Navidrome отвечает")
    func shuffleOfferFollowsLibrary() async {
        let h = makeHarness(libraryReachable: { true })
        h.server.setOffline(true)
        await h.model.start()
        await h.model.libraryProbeTask?.value
        #expect(h.model.canShuffleLibrary)

        let dead = makeHarness(libraryReachable: { false })
        dead.server.setOffline(true)
        await dead.model.start()
        await dead.model.libraryProbeTask?.value
        #expect(!dead.model.canShuffleLibrary)
    }

    @Test("401 → failed with the auth message")
    func unauthorized() async {
        let h = makeHarness()
        h.server.setFailure(.init(status: 401, body: Data(#"{"error": "auth"}"#.utf8)))
        await h.model.start()
        #expect(h.model.phase == .failed(WaveModel.authFailedMessage))
    }

    @Test("retry mid-wave keeps the playing track")
    func retryContinuesCurrentTrack() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.server.setFailure(.init(status: 401))
        await h.model.nudge(.up)
        #expect(h.model.phase == .failed(WaveModel.authFailedMessage))

        h.server.setFailure(nil)
        await h.model.retry()
        #expect(h.model.phase == .ready)
        #expect(h.player.playCalls.count == 1)
        #expect(h.player.state.currentTrack?.id == "t1")
    }

    @Test("an action error with a state is a toast, not a failed phase")
    func actionErrorKeepsPhase() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.server.setOffline(true)
        await h.model.nudge(.up)
        #expect(h.model.phase == .ready)
    }

    @Test("ask blocks a second send while waiting and shows the answer")
    func askBlocksRepeat() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let gate = h.server.gate("ask")

        let first = Task { await h.model.ask("что-то злое") }
        await gate.arrived()
        #expect(h.model.isAsking)
        await h.model.ask("ещё раз")
        gate.open()
        _ = await first.value

        #expect(!h.model.isAsking)
        #expect(h.transport.requests.filter { $0.url?.lastPathComponent == "ask" }.count == 1)
        #expect(h.model.state?.answer == "Понял: что-то злое")
    }

    @Test("ask reports success only when the server answered: the field clears on true, keeps the text on false")
    func askReportsServerAnswer() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        #expect(await h.model.ask("что-то злое"))
        #expect(await h.model.ask("   ") == false)

        h.server.setOffline(true)
        #expect(await h.model.ask("тише") == false)
        #expect(!h.model.isAsking)
    }

    @Test("ask before «Включить волну»: «Начнёт с» и старт берут queue[0] из ответа /ask, а не прежний")
    func askBeforeStartUsesAnsweredQueue() async {
        let h = makeHarness()
        await h.model.prepare()
        #expect(h.model.state?.queue.first?.id == "t1")
        h.server.askHead = 5
        #expect(await h.model.ask("джаз"))
        #expect(h.model.state?.queue.first?.id == "t6")
        await h.model.start()
        await settle(h)
        #expect(h.player.playCalls.first?.first == "t6")
    }

    @Test("send: поле пустеет и фокус снимается только после ответа сервера, при ошибке текст остаётся")
    func sendClearsFieldAndReportsAnswer() async {
        final class Box { var text = ""; var answered = 0; var accepts = true }
        let box = Box()
        let field = Binding(get: { box.text }, set: { box.text = $0 })
        let actions = WaveActions(ask: { _ in box.accepts })

        box.text = "джаз"
        await actions.send("джаз", clearing: field) { box.answered += 1 }.value
        #expect(box.text.isEmpty)
        #expect(box.answered == 1)

        box.accepts = false
        box.text = "тише"
        await actions.send("тише", clearing: field) { box.answered += 1 }.value
        #expect(box.text == "тише")
        #expect(box.answered == 1)
    }

    @Test("черновик «Скажи словами» в модели: закрыл лист — текст на месте; пустеет после ответа, при ошибке остаётся")
    func askDraftSurvivesSheet() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        // Поле листа пишет в модель: новый лист (вкладка или плеер) получает тот же черновик.
        func openSheet() -> WaveActions {
            WaveActions(ask: { await h.model.ask($0) },
                        askDraft: Binding(get: { h.model.askDraft }, set: { h.model.askDraft = $0 }))
        }
        openSheet().askDraft.wrappedValue = "что-то злое для зала"
        #expect(openSheet().askDraft.wrappedValue == "что-то злое для зала")

        // Ответ с ошибкой пришёл, когда лист уже закрыт: текст остаётся.
        h.server.setOffline(true)
        let failing = openSheet()
        await failing.send("что-то злое для зала", clearing: failing.askDraft).value
        #expect(openSheet().askDraft.wrappedValue == "что-то злое для зала")

        // Сервер принял: черновик пуст и в следующем листе.
        h.server.setOffline(false)
        let sheet = openSheet()
        await sheet.send("что-то злое для зала", clearing: sheet.askDraft).value
        #expect(h.model.askDraft.isEmpty)
        #expect(openSheet().askDraft.wrappedValue.isEmpty)
    }

    @Test("Return в поле на несколько строк отправляет, вставленные переносы становятся пробелами")
    func askFieldReturnSends() {
        #expect(WaveAskField.newlines(old: "джаз", new: "джаз") == nil)
        let typed = WaveAskField.newlines(old: "джаз", new: "джаз\n")
        #expect(typed?.text == "джаз" && typed?.send == true)
        let pasted = WaveAskField.newlines(old: "", new: "спокойнее\nпод учёбу")
        #expect(pasted?.text == "спокойнее под учёбу" && pasted?.send == false)
    }

    @Test("nudge updates the state and the tail, the playing track stays")
    func nudgeKeepsPlayingTrack() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.nudge(.up)
        #expect(h.model.state?.course.y == 0.65)
        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.player.playCalls.count == 1)
    }

    @Test("setCourse clears the draft it sent")
    func setCourseClearsDraft() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.model.draftCourse = (x: 0.3, y: 0.8)
        await h.model.setCourse(x: 0.3, y: 0.8)
        #expect(h.model.draftCourse == nil)
        #expect(h.model.state?.course.y == 0.8)
    }

    @Test("dislike moves on at once, reports disliked when the undo window closes, never skipped")
    func dislikeMovesOn() async {
        let h = makeHarness(dislikeUndoWindow: .milliseconds(1))
        await h.model.start()
        await settle(h)

        await h.model.dislike()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t2")

        await h.model.dislikeTask?.value
        await settle(h)
        #expect(h.server.events == ["started:t1", "started:t2", "disliked:t1"])
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("«Не нравится»: пока окно «Вернуть» открыто, событие не уходит; commit отправляет его сразу")
    func dislikeWaitsForUndoWindow() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        await h.model.dislike()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.server.events == ["started:t1", "started:t2"])

        // Ушёл с экрана или свернул приложение.
        h.model.commitPendingDislike()
        await settle(h)
        #expect(h.server.events == ["started:t1", "started:t2", "disliked:t1"])
        h.model.commitPendingDislike()
        await settle(h)
        #expect(h.server.events.filter { $0.hasPrefix("disliked") }.count == 1)
    }

    @Test("«Вернуть»: disliked не уходит, прошлая песня снова играет с того же места")
    func undoDislikeKeepsTrack() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.player.state.position = 42
        await settle(h)

        await h.model.dislike()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t2")

        await h.model.undoDislike()
        await settle(h)
        await h.model.dislikeTask?.value
        h.model.commitPendingDislike()
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.player.state.position == 42)
        #expect(h.model.current?.id == "t1")
        #expect(h.model.isPlayingWave)
        #expect(!h.server.events.contains { $0.hasPrefix("disliked") || $0.hasPrefix("skipped") })
        #expect(h.server.events.last == "started:t1")
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("второе «Не нравится» подряд: первое уходит сразу, окно открыто для второго")
    func secondDislikeCommitsFirst() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        await h.model.dislike()
        await settle(h)
        await h.model.dislike()
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t3")
        #expect(h.server.events.contains("disliked:t1"))
        #expect(!h.server.events.contains("disliked:t2"))
        #expect(!h.server.events.contains { $0.hasPrefix("skipped") })
    }

    @Test("«Дальше» и сразу «Не нравится»: отметка за песню на экране, а не за ту, что ещё звучит")
    func dislikeAfterSkipMarksTheShownTrack() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        // «Дальше»: индекс уже на t2, звук и currentTrack ещё t1.
        h.player.beginMove(to: 1)
        h.model.playerStateDidChange()
        #expect(h.model.current?.id == "t2")

        await h.model.dislike()
        await settle(h)
        h.model.commitPendingDislike()
        await settle(h)

        #expect(h.server.events.contains("disliked:t2"))
        #expect(!h.server.events.contains("disliked:t1"))
        #expect(h.player.state.currentTrack?.id == "t3")
    }

    @Test("два быстрых «Не нравится», пока экран ещё на той же песне: одна отметка, один пропуск")
    func repeatedDislikeOnSameTrackIsIgnored() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        // Наблюдатель ещё не донёс сдвиг плеера до экрана между двумя тапами.
        h.player.observer = nil
        await h.model.dislike()
        let second = await h.model.dislike()
        h.player.observer = h.model
        await settle(h)
        h.model.commitPendingDislike()
        await settle(h)

        #expect(!second)
        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.server.events.filter { $0.hasPrefix("disliked") } == ["disliked:t1"])
    }

    @Test("«Не нравится», пока волна не играет: шапка сразу без песни, «Продолжить волну» её не включает")
    func dislikeWhileNotPlayingHidesTrackAndCommitsOnContinue() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        try await h.player.play(tracks: [WaveAPIFixtures.track("album1").displayableSong], startIndex: 0)
        await settle(h)
        #expect(!h.model.isPlayingWave)
        let head = try #require(h.model.current?.id)

        await h.model.dislike()
        #expect(h.model.current?.id != head)
        #expect(!h.model.upNext.contains { $0.id == head })

        await h.model.start()
        await settle(h)
        #expect(h.model.isPlayingWave)
        #expect(h.player.state.currentTrack?.id != head)
        #expect(!(h.player.playCalls.last ?? []).contains(head))
        #expect(h.server.events.contains("disliked:\(head)"))
    }

    @Test("«Не нравится» без сети: ошибка переключения не вытесняет тост с «Вернуть»")
    func dislikeOfflineKeepsUndoToast() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.player.skipError = URLError(.notConnectedToInternet)

        await h.model.dislike()

        #expect(h.toast.current?.action == .undoDislike(trackId: "t1"))
        await h.model.undoDislike()
        h.model.commitPendingDislike()
        await settle(h)
        #expect(!h.server.events.contains { $0.hasPrefix("disliked") })
    }

    @Test("«Не нравится» на своей песне: просто дальше, без disliked и без «Вернуть»")
    func dislikeOnUserSongOnlySkips() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-a").displayableSong)
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "mine-a")
        let before = h.server.events

        await h.model.dislike()
        await settle(h)
        h.model.commitPendingDislike()
        await settle(h)

        #expect(h.model.isPlayingWave)
        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.toast.current?.action == nil)
        #expect(h.toast.current?.message.hasPrefix("Пропускаю") == true)
        #expect(!h.server.events.contains { $0.hasPrefix("disliked") })
        #expect(h.server.events.dropFirst(before.count).allSatisfy { !$0.hasSuffix(":mine-a") })
    }

    @Test("две песни «следующей» посреди волны: последняя поставленная играет первой, как обещал тост")
    func lastInsertedUserSongPlaysFirst() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-a").displayableSong)
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-b").displayableSong)
        await settle(h)

        #expect(h.player.state.queue.dropFirst().prefix(2).map(\.id) == ["mine-b", "mine-a"])
    }

    // MARK: - «Не в волну»

    @Test("«Не в волну» на играющей: сразу дальше как пропуск, hidden уходит сразу, двойник скрыт, тост с «Вернуть»")
    func hideSongSkipsAtOnce() async throws {
        let h = makeHarness()
        h.server.songs = ["t1": ("Кино", "Лето (Remastered)"), "t5": ("КИНО", "Лето")]
        await h.model.start()
        await settle(h)
        let track = try #require(h.model.current)

        await h.model.hide(.song, track: track)?.value
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.server.events.contains("hidden:t1"))
        #expect(h.server.events.contains("skipped:t1"))
        #expect(!h.server.events.contains { $0.hasPrefix("disliked") })
        #expect(h.model.waveHiddenIds == ["t1", "t5"])
        #expect(!h.player.upcomingIds.contains("t1") && !h.player.upcomingIds.contains("t5"))
        #expect(h.toast.current?.action == .undoWaveHide(.song(id: "t1")))
        #expect(h.toast.current?.message == "Больше не поставлю «Лето»")
        #expect(h.toast.current?.duration == 5)
    }

    @Test("«Вернуть» после «Не в волну»: unhide на сервер, песня снова играет с того же места")
    func undoHideReturnsTrack() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        h.player.state.position = 42
        await settle(h)
        let track = try #require(h.model.current)
        await h.model.hide(.song, track: track)?.value
        await settle(h)

        await h.model.undoHide(.song(id: "t1"))
        await settle(h)

        #expect(h.server.events.contains("unhide:t1"))
        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.player.state.position == 42)
        #expect(h.model.waveHiddenIds.isEmpty)
        #expect(h.toast.current?.message == "Вернул в волну")
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
    }

    @Test("«Исполнителя на неделю»: days 7, все его песни уходят из очереди, тост с датой конца")
    func hideArtistForWeek() async throws {
        let h = makeHarness()
        h.server.songs = ["t1": ("Кино", "Лето"), "t3": ("КИНО", "Группа крови"), "t4": ("Кино, Цой", "Кукушка")]
        await h.model.start()
        await settle(h)
        let track = try #require(h.model.current)

        await h.model.hide(.artistWeek, track: track)?.value
        await settle(h)

        #expect(h.server.events.contains("artist_hidden:t1:7"))
        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.model.waveHiddenIds == ["t1", "t3", "t4"])
        #expect(!h.player.upcomingIds.contains("t3") && !h.player.upcomingIds.contains("t4"))
        #expect(h.toast.current?.message.hasPrefix("Не поставлю Кино до ") == true)
        #expect(h.toast.current?.action == .undoWaveHide(.artist(name: "Кино")))
    }

    @Test("сервер не принял «Не в волну»: строка вернулась в подборку, тост об ошибке, волна не в ошибке")
    func hideFailureRollsBack() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.loadPicks()
        let pick = try #require(h.model.picks.first)
        h.server.setFailure(.init(status: 500))

        let task = h.model.hide(.song, track: pick.track)
        #expect(h.model.picks.map(\.id) == ["t25"])
        #expect(h.model.waveHiddenIds == ["t20"])
        await task?.value
        await settle(h)

        #expect(h.model.picks.map(\.id) == ["t20", "t25"])
        #expect(h.model.waveHiddenIds.isEmpty)
        #expect(h.toast.current?.message == "Не удалось убрать из волны")
        #expect(h.model.phase == .ready)
        #expect(h.player.state.currentTrack?.id == "t1")
    }

    @Test("сервер не принял «Вернуть»: скрытие остаётся, тост об ошибке")
    func undoHideFailureKeepsHidden() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.loadPicks()
        let pick = try #require(h.model.picks.first)
        await h.model.hide(.song, track: pick.track)?.value
        await settle(h)
        h.server.setFailure(.init(status: 500))

        await h.model.undoHide(.song(id: "t20"))
        await settle(h)

        #expect(h.model.waveHiddenIds == ["t20"])
        #expect(h.model.picks.map(\.id) == ["t25"])
        #expect(h.toast.current?.message == "Не удалось вернуть в волну")
    }

    @Test("без сети «Не в волну» и сразу «Вернуть»: скрытие снято на клиенте, unhide не уходит, ошибки нет")
    func undoHideOfflineDropsLocalHide() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.loadPicks()
        let pick = try #require(h.model.picks.first)
        h.server.setOffline(true)

        let task = h.model.hide(.song, track: pick.track)
        await h.model.undoHide(.song(id: "t20"))
        await task?.value
        await settle(h)

        #expect(h.model.waveHiddenIds.isEmpty)
        #expect(h.model.picks.map(\.id) == ["t20", "t25"])
        #expect(h.toast.current?.message == "Вернул в волну")
        #expect(!h.transport.requests.contains { $0.url?.lastPathComponent == "unhide" })
    }

    @Test("своя песня («Ты добавил»): «Не в волну» не предлагается и не срабатывает")
    func hideOwnSongIsRefused() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-a").displayableSong)
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)
        let mine = try #require(h.model.current)
        #expect(mine.id == "mine-a")

        #expect(!h.model.canHideCurrent)
        #expect(h.model.hide(.song, track: mine) == nil)
        await settle(h)
        #expect(!h.server.events.contains { $0.hasPrefix("hidden") })
        #expect(h.player.state.currentTrack?.id == "mine-a")
    }

    @Test("Настройки: список «Не ставлю в волну», «Вернуть» убирает строку сразу, ошибка сервера её возвращает")
    func hiddenListUnhide() async {
        let h = makeHarness()
        h.server.hiddenList = WaveHiddenList(songs: [WaveAPIFixtures.track("t30")], artists: [.init(name: "Кино", until: nil)])
        await h.model.loadHiddenList()
        #expect(h.model.hiddenListPhase == .ready)
        #expect(h.model.hiddenList?.count == 2)

        let returned = await h.model.unhide(.song(id: "t30"))
        #expect(returned)
        #expect(h.model.hiddenList?.songs.isEmpty == true)
        #expect(h.server.events.contains("unhide:t30"))

        h.server.setFailure(.init(status: 500))
        let failed = await h.model.unhide(.artist(name: "Кино"))
        #expect(!failed)
        #expect(h.model.hiddenList?.artists.map(\.name) == ["Кино"])

        await h.model.loadHiddenList()
        #expect(h.model.hiddenListPhase != .ready)
        #expect(h.model.hiddenList?.count == 1)
    }

    @Test("hideIds: песня с двойником под другим id, исполнитель целиком, чужие не задеты")
    func hideIdsTwinsAndArtist() {
        func track(_ id: String, _ artist: String, _ title: String) -> WaveTrack {
            WaveTrack(id: id, title: title, artist: artist, album: "", albumId: "", coverArt: nil, duration: 200,
                      x: 0.5, y: 0.5, energySource: .audiomuse, isNew: false, why: "")
        }
        let tracks = [track("a", "Car-Man", "Чио-Чио-сан"), track("b", "Кар-Мэн", "Чио-Чио-сан"),
                      track("c", "Car-Man", "Комарики"), track("d", "Кино", "Чио-Чио-сан")]
        #expect(WaveModel.hideIds(.song, of: tracks[0], among: tracks) == ["a", "b"])
        #expect(WaveModel.hideIds(.artist, of: tracks[0], among: tracks) == ["a", "b", "c"])
        #expect(WaveModel.hideIds(.artistWeek, of: tracks[3], among: tracks) == ["d"])
    }

    @Test("«Повторить» после ошибки, пока играет своя песня: она не обрывается")
    func retryKeepsUserSong() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-a").displayableSong)
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "mine-a")

        h.server.setFailure(.init(status: 401))
        await h.model.nudge(.up)
        #expect(h.model.phase == .failed(WaveModel.authFailedMessage))
        h.server.setFailure(nil)
        await h.model.retry()
        await settle(h)

        #expect(h.model.phase == .ready)
        #expect(h.player.playCalls.count == 1)
        #expect(h.player.state.currentTrack?.id == "mine-a")
    }

    @Test("песня, добавленная посреди правки хвоста, становится своей и не срезается")
    func userSongAddedDuringTailEditSurvives() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        // Ответ на started:t2 сдвигает очередь сервера: волна дописывает хвост, а человек в этот момент
        // добавляет свою песню.
        h.player.beforeAppend = { await h.player.addToQueue(WaveAPIFixtures.track("mine-a").displayableSong) }
        try await h.player.skipToNext()
        await settle(h)
        await h.model.tailTask?.value
        #expect(h.model.userQueued == ["mine-a"])
        #expect(h.player.upcomingIds.first == "mine-a")

        await h.model.nudge(.up)
        await settle(h)
        #expect(h.player.upcomingIds.first == "mine-a")
        #expect(Array(h.player.upcomingIds.dropFirst()) == Array(h.server.queueIds.dropFirst()))
    }

    @Test("skip moves the player on and the sync reports skipped once")
    func skipReportsOnce() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.skip()
        await settle(h)
        await settle(h)
        #expect(h.server.events == ["started:t1", "skipped:t1", "started:t2"])
    }

    @Test("sync mid track change: the tail is not rebuilt from the old track, so nothing is duplicated")
    func replaceTailWaitsForTrackChange() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let before = h.player.state.queue.map(\.id)

        h.player.beginMove(to: 1)
        h.model.playerStateDidChange()
        await h.model.nudge(.up)   // ответ сервера правит хвост посреди смены трека
        #expect(h.player.state.queue.map(\.id) == before)

        h.player.finishMove()
        await settle(h)
        let ids = h.player.state.queue.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(h.player.upcomingIds == Array(h.server.queueIds.dropFirst()))
        #expect(h.server.events == ["started:t1", "skipped:t1", "started:t2"])
    }

    @Test("a star set elsewhere (⌘L, player bar) reports liked once and lights the heart")
    func externalStarReportsLiked() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        #expect(!h.model.isCurrentLiked)

        h.favorites.starred.insert("t1")
        NotificationCenter.default.post(name: .cassetteFavoriteDidChange, object: nil)
        await h.model.eventTask?.value
        NotificationCenter.default.post(name: .cassetteFavoriteDidChange, object: nil)
        await h.model.eventTask?.value

        #expect(h.model.isCurrentLiked)
        #expect(h.server.events == ["started:t1", "liked:t1"])
    }

    @Test("toggleLike stars and unstars with the matching events")
    func toggleLike() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        #expect(!h.model.isCurrentLiked)
        await h.model.toggleLike()
        #expect(h.model.isCurrentLiked)
        await h.model.toggleLike()
        #expect(!h.model.isCurrentLiked)
        #expect(h.favorites.calls == ["star:t1", "unstar:t1"])
        // Звезда постит уведомление посреди toggleLike: событие всё равно одно.
        #expect(h.server.events == ["started:t1", "liked:t1", "unliked:t1"])
    }

    @Test("лайк: сердце горит с нажатия, повторный тап во время запроса не снимает звезду")
    func likeIsOptimisticAndIgnoresRepeat() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let gate = WaveGate()
        h.favorites.gate = gate

        let first = Task { await h.model.toggleLike() }
        await gate.arrived()
        #expect(h.model.isCurrentLiked)
        #expect(await h.model.toggleLike() == false)
        #expect(h.model.isCurrentLiked)
        gate.open()
        #expect(await first.value)

        #expect(h.model.isCurrentLiked)
        #expect(h.model.pendingLike == nil)
        #expect(h.favorites.calls == ["star:t1"])
        #expect(h.server.events == ["started:t1", "liked:t1"])
    }

    @Test("сердце в плеере не из волны: то же правило, без события волне")
    func playerLikeUsesSameRule() async {
        let h = makeHarness()
        let gate = WaveGate()
        h.favorites.gate = gate

        let first = Task { await h.model.toggleLike(songId: "album1") }
        await gate.arrived()
        #expect(h.model.isLiked(songId: "album1"))
        #expect(await h.model.toggleLike(songId: "album1") == false)
        gate.open()
        #expect(await first.value)
        #expect(h.model.isLiked(songId: "album1"))
        #expect(h.favorites.calls == ["star:album1"])
        #expect(h.server.events.isEmpty)
    }

    @Test("стрелка курса: подпись сразу, та же стрелка во время запроса не шлёт второй шаг")
    func nudgeIsOptimisticAndIgnoresRepeat() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let gate = h.server.gate("nudge")

        let first = Task { await h.model.nudge(.up) }
        await gate.arrived()
        #expect(h.model.pendingCourse?.label == "энергичнее")
        await h.model.nudge(.up)
        gate.open()
        await first.value

        #expect(h.model.pendingCourse == nil)
        #expect(h.model.state?.course.y == 0.65)
        #expect(h.transport.requests.filter { $0.url?.lastPathComponent == "nudge" }.count == 1)
    }

    @Test("ползунки: стоят где поставили до ответа, повтор не шлёт второй запрос, ответ их принимает")
    func tuneIsOptimisticAndIgnoresRepeat() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        #expect(h.model.state?.tune == WaveTune(flow: 0.3))
        let gate = h.server.gate("tune")
        let wanted = WaveTune(flow: 0)

        let first = Task { await h.model.setTune(wanted) }
        await gate.arrived()
        #expect(h.model.pendingTune == wanted)
        await h.model.setTune(wanted)
        gate.open()
        await first.value

        #expect(h.model.pendingTune == nil)
        #expect(h.model.state?.tune == wanted)
        let sent = h.transport.requests.filter { $0.url?.lastPathComponent == "tune" }
        #expect(sent.count == 1)
        #expect(sent.first.map(WaveAPIFixtures.bodyJSON) == ["flow": "0"])
        #expect(h.player.state.currentTrack?.id == "t1")
    }

    @Test("ползунки: ошибка сервера возвращает их на принятое")
    func tuneFailureRestores() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let gate = h.server.gate("tune")
        let change = Task { await h.model.setTune(WaveTune(flow: 1)) }
        await gate.arrived()
        h.server.setOffline(true)
        gate.open()
        await change.value
        #expect(h.model.pendingTune == nil)
        #expect(h.model.state?.tune == WaveTune(flow: 0.3))
    }

    @Test("«Как обычно»: подпись сразу, ошибка сервера снимает ожидание")
    func resetIsOptimistic() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.nudge(.up)
        let gate = h.server.gate("reset")

        let reset = Task { await h.model.reset() }
        await gate.arrived()
        #expect(h.model.pendingCourse?.label == WaveModel.resetLabel)
        await h.model.reset()
        h.server.setOffline(true)
        gate.open()
        await reset.value
        #expect(h.model.pendingCourse == nil)
        #expect(h.transport.requests.filter { $0.url?.lastPathComponent == "reset" }.count == 1)
    }

    @Test("своя песня посреди волны: сразу за играющей, ответ сервера её не стирает, волна не выключается")
    func userQueuedSurvivesServerReply() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-a").displayableSong)
        await h.player.addToQueue(WaveAPIFixtures.track("mine-b").displayableSong)
        await settle(h)
        #expect(h.model.userQueued == ["mine-a", "mine-b"])
        #expect(Array(h.player.upcomingIds.prefix(2)) == ["mine-a", "mine-b"])
        // «Дальше:» на плашке курса — то, что правда заиграет следующим.
        #expect(h.model.next?.id == "mine-a")

        await h.model.nudge(.up)
        await settle(h)
        #expect(Array(h.player.upcomingIds.prefix(2)) == ["mine-a", "mine-b"])
        #expect(Array(h.player.upcomingIds.dropFirst(2)) == Array(h.server.queueIds.dropFirst()))

        try await h.player.skipToNext()
        await settle(h)
        #expect(h.model.isPlayingWave)
        #expect(h.player.state.currentTrack?.id == "mine-a")
        #expect(h.model.userQueued == ["mine-b"])
        #expect(h.player.upcomingIds.first == "mine-b")

        try await h.player.skipToNext()
        try await h.player.skipToNext()
        await settle(h)
        #expect(h.model.isPlayingWave)
        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.model.userQueued.isEmpty)
        // За свои песни волне ни started, ни skipped.
        #expect(h.server.events == ["started:t1", "skipped:t1", "started:t2"])
    }

    @Test("убранная волновая строка не возвращается с ответом; чужая очередь выключает волну и свои песни")
    func removedWaveRowStaysRemoved() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.player.removeFromQueue(at: 2)
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-a").displayableSong)
        await h.model.nudge(.up)
        await settle(h)
        #expect(!h.player.upcomingIds.contains("t3"))
        #expect(h.player.upcomingIds.first == "mine-a")

        try await h.player.play(tracks: [WaveAPIFixtures.track("album1").displayableSong], startIndex: 0)
        await settle(h)
        #expect(!h.model.isPlayingWave)
        #expect(h.model.userQueued.isEmpty)
    }

    // MARK: «Скажи словами» и «Включить сейчас»

    /// Волна играет t1, за ней своя mine-a; /ask поворачивает курс и даёт хвост t20, t21, t22.
    private func askTurnsCourse() async -> Harness {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.player.playNext(WaveAPIFixtures.track("mine-a").displayableSong)
        await settle(h)
        h.server.askCourse = (y: 0.9, tail: ["t20", "t21", "t22"])
        #expect(await h.model.ask("что-то злое для зала"))
        await settle(h)
        return h
    }

    @Test("ask повернул курс: песня не обрывается, тост «Включить сейчас» на первую новую песню")
    func askOffersCourseNow() async {
        let h = await askTurnsCourse()

        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.player.playCalls.count == 1)
        #expect(h.toast.current?.action == .playCourseNow(trackId: "t20"))
        #expect(h.player.upcomingIds == ["mine-a", "t20", "t21", "t22"])
        #expect(h.server.events == ["started:t1"])
    }

    @Test("«Включить сейчас»: играет первая новая, без skipped и без новой волны; своя песня следом")
    func playCourseNowKeepsUserQueue() async {
        let h = await askTurnsCourse()
        let suspends = h.player.wavePlayingCalls

        await h.model.playCourseNow(trackId: "t20")
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t20")
        #expect(h.model.current?.id == "t20")
        #expect(h.model.isPlayingWave)
        // Голова очереди прежняя: это не playWave, своя очередь не стёрта.
        #expect(h.player.playCalls.last?.first == "t1")
        #expect(h.player.wavePlayingCalls == suspends)
        #expect(h.model.userQueued == ["mine-a"])
        #expect(h.player.upcomingIds.first == "mine-a")
        #expect(h.server.events == ["started:t1", "started:t20"])
    }

    @Test("после тоста включили песню из подборки: тост уходит, старое «Включить сейчас» ничего не делает")
    func courseOfferStaleAfterPlayWave() async {
        let h = await askTurnsCourse()
        #expect(h.toast.current?.action == .playCourseNow(trackId: "t20"))

        await h.model.play(pick: WavePick(track: WaveAPIFixtures.track("t25"), reason: "Любимое", loved: true))
        await settle(h)
        #expect(h.toast.current == nil)
        let calls = h.player.playCalls.count

        await h.model.playCourseNow(trackId: "t20")
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t25")
        #expect(h.player.playCalls.count == calls)
        #expect(!h.server.events.contains { $0.hasPrefix("skipped") })
    }

    @Test("карту или ползунок увели далеко: хвост уже новый, тост «Включить сейчас»; рядом тоста нет",
          arguments: [(0.55, 0.9, true), (0.55, 0.6, false), (0.85, 0.5, true), (0.25, 0.5, true), (0.7, 0.5, false)])
    func farCourseOffersNow(x: Double, y: Double, offers: Bool) async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        await h.model.setCourse(x: x, y: y)
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.toast.current?.action == (offers ? .playCourseNow(trackId: "t2") : nil))
    }

    // MARK: «Волна от песни» (SIM-02)

    @Test("волна от песни: играет сразу, хвост от неё")
    func waveFromSong() async {
        let h = makeHarness()
        let song = DisplayableSong(from: Song(id: "t20", title: "t20", artistId: "ar",
                                              replayGain: ReplayGain(trackGain: -7)))
        #expect(await h.model.playWave(from: song) == .handled)
        await settle(h)
        #expect(h.player.playCalls == [["t20"]])
        // API волны их не знает: без исходной песни громкость прыгала, а исполнитель не открывался.
        #expect(h.player.state.queue.first?.replayGainTrackGain == -7)
        #expect(h.player.state.queue.first?.artistId == "ar")
        #expect(h.model.isPlayingWave)
        #expect(h.player.upcomingIds.first == "t21")
        #expect(h.model.pendingCourse == nil)
    }

    @Test("волна не знает песню или молчит: песня доигрывает вне волны, зовущий собирает Instant Mix", arguments: [false, true])
    func waveFromSongFallsBack(offline: Bool) async {
        let h = makeHarness()
        h.server.unknownSeeds = ["mine-a"]
        h.server.setOffline(offline)
        #expect(await h.model.playWave(from: WaveAPIFixtures.track("mine-a").displayableSong) == .songAlone)
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "mine-a")
        #expect(!h.model.isPlayingWave)
        #expect(h.player.wavePlayingCalls == [true, false])
        #expect(h.toast.current == nil)
    }

    @Test("ask «не понял»: курс тот же, тоста нет, песня та же")
    func askNotUnderstoodOffersNothing() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        #expect(await h.model.ask("бла-бла"))
        await settle(h)

        #expect(h.toast.current == nil)
        #expect(h.player.state.currentTrack?.id == "t1")
    }

    @Test("ask с ошибкой: песня та же, тост с причиной без «Включить сейчас»")
    func askErrorKeepsSong() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        #expect(await h.model.ask("поспокойнее"))
        #expect(h.model.state?.answer != nil)
        h.server.askCourse = (y: 0.9, tail: ["t20"])
        h.server.setOffline(true)

        #expect(await h.model.ask("что-то злое") == false)

        // Прошлый ответ под новым вопросом читался бы как ответ на него.
        #expect(h.model.state?.answer == nil)
        #expect(h.model.state?.answerTrackIds.isEmpty == true)

        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.toast.current?.message == WaveModel.unavailableMessage)
        #expect(h.toast.current?.action == nil)
    }

    @Test("ask, пока волна не играет: тоста нет, ничего не включается само")
    func askBeforeStartOffersNothing() async {
        let h = makeHarness()
        await h.model.prepare()
        h.server.askCourse = (y: 0.9, tail: ["t20"])

        #expect(await h.model.ask("что-то злое"))

        #expect(h.toast.current == nil)
        #expect(h.player.playCalls.isEmpty)
    }

    @Test("песня сменилась сама: тост «Включить сейчас» уходит")
    func courseOfferLeavesWithTrack() async throws {
        let h = await askTurnsCourse()
        #expect(h.toast.current?.action != nil)

        try await h.player.skipToNext()
        await settle(h)

        #expect(h.toast.current == nil)
    }

    @Test("prepare shows map and state in idle without playing")
    func prepareDoesNotPlay() async {
        let h = makeHarness()
        await h.model.prepare()
        #expect(h.model.phase == .idle)
        #expect(h.model.map == WaveAPIFixtures.map)
        #expect(h.model.current?.id == "t1")
        #expect(h.player.playCalls.isEmpty)
        #expect(h.server.events.isEmpty)
        await h.model.start()
        await settle(h)
        #expect(h.model.phase == .ready)
        #expect(h.player.playCalls.count == 1)
    }

    @Test("«Назад»: экран показывает звучащий трек, даже если сервер не вернул его в голову очереди")
    func previousShowsWhatPlays() async throws {
        let h = makeHarness()
        h.server.startedMovesBack = false
        await h.model.start()
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)
        #expect(h.model.current?.id == "t2")

        h.player.state.position = 1
        try await h.player.skipToPrevious()
        await settle(h)

        #expect(h.player.state.currentTrack?.id == "t1")
        #expect(h.server.queueIds.first == "t2")
        #expect(h.model.current?.id == "t1")
        #expect(h.model.current?.title == "Title t1")
        #expect(h.model.upNext.first?.id == "t2")
        #expect(h.player.upcomingIds.first == "t2")
        // Назад не пропуск: skipped за t2 не уходит, started за t1 уходит.
        #expect(h.server.events == ["started:t1", "skipped:t1", "started:t2", "started:t1"])
    }

    @Test("«Назад» после трёх секунд начинает тот же трек, экран не меняется")
    func previousAfterThreeSecondsRestarts() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        try await h.player.skipToNext()
        await settle(h)
        h.player.state.position = 40
        await settle(h)
        try await h.player.skipToPrevious()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.player.state.position == 0)
        #expect(h.model.current?.id == "t2")
        #expect(h.server.events == ["started:t1", "skipped:t1", "started:t2"])
    }

    @Test("быстрые «дальше, дальше, назад»: экран сразу за индексом плеера, события только за сыгранное")
    func rapidSkipsFollowThePlayer() async {
        let h = makeHarness()
        await h.model.start()
        await settle(h)

        // Плеер сдвигает индекс сразу, звук и currentTrack приходят позже.
        h.player.beginMove(to: 1)
        h.model.playerStateDidChange()
        #expect(h.model.current?.id == "t2")
        h.player.beginMove(to: 2)
        h.model.playerStateDidChange()
        #expect(h.model.current?.id == "t3")
        #expect(h.model.upNext.first?.id == "t4")
        h.player.beginMove(to: 1)
        h.model.playerStateDidChange()
        #expect(h.model.current?.id == "t2")

        h.player.finishMove()
        await settle(h)
        #expect(h.player.state.currentTrack?.id == "t2")
        #expect(h.model.current?.id == "t2")
        #expect(h.server.events == ["started:t1", "skipped:t1", "started:t2"])
    }

    @Test("ответ сервера с другой головой не перебивает то, что играет")
    func serverHeadDoesNotOverrideThePlayer() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let gate = h.server.gate("nudge")
        let nudge = Task { await h.model.nudge(.up) }
        await gate.arrived()
        try await h.player.skipToNext()
        h.model.playerStateDidChange()
        #expect(h.model.current?.id == "t2")
        gate.open()
        await nudge.value
        await settle(h)
        #expect(h.model.current?.id == "t2")
        #expect(h.player.state.currentTrack?.id == "t2")
    }

    @Test("ушли из волны: экран снова показывает, с чего волна продолжит")
    func leavingTheWaveShowsTheServerHead() async throws {
        let h = makeHarness()
        await h.model.start()
        await settle(h)
        let album = (1...2).map { WaveAPIFixtures.track("album\($0)").displayableSong }
        try await h.player.play(tracks: album, startIndex: 0)
        await settle(h)
        #expect(!h.model.isPlayingWave)
        #expect(h.model.playing == nil)
        #expect(h.model.current?.id == h.server.queueIds.first)
    }

    @Test("скип: дальше по очереди, в конце пауза или по кругу; назад до трёх секунд, потом сначала")
    func skipSteps() {
        #expect(PlayerService.nextStep(index: 0, count: 3, repeatAll: false) == .play(1))
        #expect(PlayerService.nextStep(index: 2, count: 3, repeatAll: false) == .endOfQueue)
        #expect(PlayerService.nextStep(index: 2, count: 3, repeatAll: true) == .play(0))
        #expect(PlayerService.previousStep(index: 2, position: 2.9) == .play(1))
        #expect(PlayerService.previousStep(index: 2, position: 3) == .restart)
        #expect(PlayerService.previousStep(index: 0, position: 0) == .restart)
    }

    @Test("свайп назад: прошлый трек и после трёх секунд, на первом треке сначала")
    func swipeBackStep() {
        #expect(PlayerService.previousStep(index: 2, position: 40, alwaysTrack: true) == .play(1))
        #expect(PlayerService.previousStep(index: 2, position: 1, alwaysTrack: true) == .play(1))
        #expect(PlayerService.previousStep(index: 0, position: 40, alwaysTrack: true) == .restart)
    }

    @Test("текущий и следующие: играющий из очереди, а если его там нет — вся очередь следом")
    func currentAndUpNext() {
        let queue = ["t2", "t3", "t4"].map { WaveAPIFixtures.track($0) }
        #expect(WaveModel.current(queue: queue, playing: nil)?.id == "t2")
        #expect(WaveModel.upNext(queue: queue, after: queue[0]).map(\.id) == ["t3", "t4"])
        #expect(WaveModel.upNext(queue: queue, after: queue[1]).map(\.id) == ["t4"])
        let back = WaveAPIFixtures.track("t1")
        #expect(WaveModel.current(queue: queue, playing: back)?.id == "t1")
        #expect(WaveModel.upNext(queue: queue, after: back).map(\.id) == ["t2", "t3", "t4"])
        #expect(WaveModel.upNext(queue: [], after: nil).isEmpty)
    }

    // MARK: После очереди (MEX-02)

    /// Альбом t1, t2, t3 доиграл: плеер молчит на последней и ждёт волну.
    private func endAlbum(_ h: Harness, _ ids: [String] = ["t1", "t2", "t3"]) async throws -> DisplayableSong {
        let album = ids.map { WaveAPIFixtures.track($0).displayableSong }
        try await h.player.play(tracks: album, startIndex: album.count - 1)
        h.player.playCalls = []
        h.player.state.playbackState = .loading
        return album[album.count - 1]
    }

    @Test("альбом кончился: волна от последней песни, без неё самой и без песен альбома")
    func waveGoesOnAfterAlbum() async throws {
        let h = makeHarness()
        // Волна от t3 вернула бы и t5, которая только что звучала.
        let last = try await endAlbum(h, ["t1", "t5", "t3"])

        #expect(await h.model.continueAfterQueue(from: last) == .started)

        #expect(h.server.events.contains("seed:t3"))
        #expect(h.model.isPlayingWave && h.model.phase == .ready)
        #expect(h.player.playCalls.first?.first == "t4")
        #expect(h.player.playCalls.first?.contains("t3") == false)
        #expect(h.player.playCalls.first?.contains("t5") == false)
        #expect(h.toast.current?.message == "Волна от «\(last.title)»")
        await settle(h)
        #expect(!h.player.upcomingIds.contains("t5"))
    }

    @Test("в волне только песни альбома: не повторяется одна последняя")
    func waveOfTheSameAlbum() async throws {
        let h = makeHarness()
        let others = (4...12).map { "t\($0)" }   // вся очередь сервера от t3, кроме неё самой
        let last = try await endAlbum(h, others + ["t3"])

        #expect(await h.model.continueAfterQueue(from: last) == .started)
        #expect(h.player.playCalls.first == others)
    }

    @Test("волны нет: альбом остаётся на месте, человеку сказано почему")
    func waveAfterAlbumFails() async throws {
        let h = makeHarness()
        let last = try await endAlbum(h)
        h.server.setOffline(true)

        #expect(await h.model.continueAfterQueue(from: last) == .unavailable)
        #expect(h.player.playCalls.isEmpty && !h.model.isPlayingWave)
        #expect(h.player.state.queue.map(\.id) == ["t1", "t2", "t3"])
        #expect(h.toast.current?.message == "Волна не отвечает")
    }

    @Test("последнюю песню волна ещё не знает: идёт от той, что звучала перед ней")
    func waveFromTheSongBefore() async throws {
        let h = makeHarness()
        let last = try await endAlbum(h)
        h.server.unknownSeeds = ["t3"]

        #expect(await h.model.continueAfterQueue(from: last) == .started)
        #expect(h.server.events.filter { $0.hasPrefix("seed:") } == ["seed:t3", "seed:t2"])
        #expect(h.toast.current?.message.contains("Волна от «") == true)
    }

    @Test("на сервере нет волны: альбом просто кончился, без ошибок на экране")
    func serverWithoutWave() async throws {
        let h = makeHarness()
        let last = try await endAlbum(h)
        h.server.setFailure(WaveStubTransport.Reply(status: 404, body: Data()))

        #expect(await h.model.continueAfterQueue(from: last) == .unavailable)
        #expect(h.toast.current == nil)
    }

    @Test("пауза или своя песня, пока волна отвечает: волна не встревает", arguments: [true, false])
    func waveAfterAlbumOvertaken(pause: Bool) async throws {
        let h = makeHarness()
        let last = try await endAlbum(h)
        let gate = h.server.gate("seed")
        let start = Task { await h.model.continueAfterQueue(from: last) }
        await gate.arrived()
        if pause {
            h.player.state.playbackState = .paused
        } else {
            await h.player.playNext(WaveAPIFixtures.track("t33").displayableSong)
        }
        gate.open()

        #expect(await start.value == .overtaken)
        #expect(h.player.playCalls.isEmpty && !h.model.isPlayingWave)
    }
}

@Suite("Wave hide text")
struct WaveHideTextTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test("тосты «Не в волну»: название без хвоста, первый исполнитель, дата конца недели без точки")
    func toasts() {
        let now = Date(timeIntervalSince1970: 1_797_076_800)  // 12 дек 2026, 12:00 UTC
        let track = WaveTrack(id: "a", title: "Mama Said Knock You Out (Remastered)", artist: "LL COOL J, Boyz II Men",
                              album: "", albumId: "", coverArt: nil, duration: 200, x: 0, y: 0, energySource: .audiomuse,
                              isNew: false, why: "")
        #expect(WaveHideText.toast(.song, track: track, now: now, calendar: utc) == "Больше не поставлю «Mama Said Knock You Out»")
        #expect(WaveHideText.toast(.artist, track: track, now: now, calendar: utc) == "Больше не поставлю LL COOL J")
        #expect(WaveHideText.toast(.artistWeek, track: track, now: now, calendar: utc) == "Не поставлю LL COOL J до 19 дек")
    }

    @Test("срок в списке: «навсегда» или «до 3 янв», «до 9 мая»; первый исполнитель")
    func untilText() {
        #expect(WaveHideText.until(nil, calendar: utc) == "навсегда")
        #expect(WaveHideText.until(1_798_934_400, calendar: utc) == "до 3 янв")
        #expect(WaveHideText.until(1_778_284_800, calendar: utc) == "до 9 мая")
        #expect(WaveHideText.artistName("Кино") == "Кино")
        #expect(WaveHideText.artistName("Eminem feat. Rihanna") == "Eminem")
    }
}
