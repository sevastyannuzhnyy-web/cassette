// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(iOS)
import AVFAudio
#endif
import AudioStreaming
import Foundation
import SwiftSonic
import Testing
@testable import Cassette

// What a listener runs into: no network at the start or between songs, an album that ended and was
// added to, a scrub before the first play, songs added while shuffled, a call taken on pause.

/// Streams from a closed local port, so a start never brings sound; `offline` songs are not in the phone.
private actor DeadStreamResolver: MediaResolverProtocol {
    private(set) var asked: [String] = []
    private var offline: Set<String>
    /// Songs whose answer waits for the gate.
    private let held: Set<String>
    let gate = WaveGate()

    init(offline: Set<String>, held: Set<String> = []) {
        self.offline = offline
        self.held = held
    }

    func resolve(songId: String, serverId: UUID) async throws -> MediaSource {
        asked.append(songId)
        if held.contains(songId) { await gate.pass() }
        if offline.contains(songId) { throw CassetteError.offlineUnavailable(songId: songId) }
        return .stream(try #require(URL(string: "http://127.0.0.1:9/\(songId)")), customHeaders: [:])
    }

    func resolveRadio(_ station: InternetRadioStation) async throws -> MediaSource {
        .stream(try #require(URL(string: "http://127.0.0.1:9/\(station.id)")), customHeaders: [:])
    }
}

private func song(_ id: String) -> DisplayableSong {
    DisplayableSong(
        id: id, title: id, artist: "Radiohead", albumId: "alb1", albumName: "Kid A", artistId: "art1",
        genre: nil, duration: 300, trackNumber: nil, isDownloaded: false, coverArtId: nil, audioFormat: nil,
        replayGainTrackGain: nil, replayGainTrackPeak: nil, replayGainAlbumGain: nil, replayGainAlbumPeak: nil,
        replayGainBaseGain: nil, replayGainFallbackGain: nil
    )
}

private struct Rig {
    let container: AppContainer
    let player: PlayerService
    let state: PlayerState
    let resolver: DeadStreamResolver
}

/// Songs a, b, c with `index` current; retries far away unless the test asks for them.
@MainActor
private func makeRig(
    index: Int = 0, playback: PlaybackState = .playing, offline: Set<String> = [],
    held: Set<String> = [], retries: [Duration] = [.seconds(3600)], library: (any LibraryServiceProtocol)? = nil
) throws -> Rig {
    let container = try AppContainer(inMemory: true)
    container.serverState.activeServer = ServerSnapshot(from: ServerConfig(
        displayName: "Test", baseURL: "http://127.0.0.1:9", username: "u", isActive: true
    ))
    let state = PlayerState()
    let resolver = DeadStreamResolver(offline: offline, held: held)
    let player = PlayerService(
        state: state, mediaResolver: resolver, serverService: container.serverService,
        sessionService: container.sessionService, artworkImageCache: container.artworkImageCache,
        libraryService: library ?? container.libraryService, audioStreamCache: container.audioStreamCache,
        downloadService: container.downloadService, cacheSettings: container.cacheSettings,
        replayGainSettings: container.replayGainSettings, crossfadeSettings: container.crossfadeSettings,
        toastService: container.toastService, statsService: container.statsService,
        listenBrainzService: container.listenBrainzService, startRetryDelays: retries
    )
    state.queue = ["a", "b", "c"].map(song)
    state.currentIndex = index
    state.currentTrack = state.queue[index]
    state.duration = 300
    state.position = 42
    state.playbackState = playback
    return Rig(container: container, player: player, state: state, resolver: resolver)
}

@MainActor
@Suite("Плеер глазами слушателя", .serialized)
struct PlayerListenerTests {

    // MARK: Без сети

    @Test("включил то, чего нет в телефоне, без сети: прежняя песня и очередь на месте")
    func failedPlayKeepsWhatWasPlaying() async throws {
        let rig = try makeRig(index: 1, offline: ["x"])

        await #expect(throws: (any Error).self) {
            try await rig.player.play(tracks: [song("x")], startIndex: 0)
        }

        #expect(rig.state.queue.map(\.id) == ["a", "b", "c"])
        #expect(rig.state.currentTrack?.id == "b")
        #expect(rig.state.playbackState == .playing)
        await rig.player.stop()
    }

    @Test("включаемой песни нет в телефоне: очередь не подменяется ни на миг, волна её не теряет")
    func queueStaysUntilTheNewSongCanStart() async throws {
        let rig = try makeRig(index: 1, offline: ["x"], held: ["x"])
        let play = Task { try await rig.player.play(tracks: [song("x")], startIndex: 0) }
        await rig.resolver.gate.arrived()

        #expect(rig.state.queue.map(\.id) == ["a", "b", "c"])
        #expect(rig.state.currentIndex == 1)

        rig.resolver.gate.open()
        await #expect(throws: (any Error).self) { try await play.value }
        await rig.player.stop()
    }

    @Test("быстро выбрал другую песню: провал прежней её не глушит")
    func overtakenFailureLeavesTheNewSongAlone() async throws {
        let rig = try makeRig(offline: ["b"], held: ["b"])
        let end = Task { await rig.player.handleEndOfTrack() }
        await rig.resolver.gate.arrived()
        try await rig.player.play(tracks: [song("d")], startIndex: 0)

        rig.resolver.gate.open()
        await end.value

        #expect(rig.state.currentTrack?.id == "d")
        #expect(rig.state.playbackState == .playing)
        #expect(rig.container.toastService.current == nil)
        await rig.player.stop()
    }

    @Test("альбом кончился, новая песня не включилась: play всё ещё ведёт дальше по очереди")
    func failedPlayAfterEndKeepsTheEnd() async throws {
        let rig = try makeRig(index: 2, offline: ["x"])
        await rig.player.handleEndOfTrack()
        try? await rig.player.play(tracks: [song("x")], startIndex: 0)

        await rig.player.resume()

        #expect(rig.state.currentTrack?.id == "a")
        await rig.player.stop()
    }

    @Test("радио упало, музыку остановили: виджет не пишет «играет»")
    func widgetLearnsAboutSilence() async throws {
        let suite = "listener-widget-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let widget = { () -> SharedNowPlayingState? in
            defaults.data(forKey: SharedStorageKey.nowPlayingState.rawValue)
                .flatMap { try? JSONDecoder().decode(SharedNowPlayingState.self, from: $0) }
        }
        for stop in [false, true] {
            let rig = try makeRig()
            await rig.player.setWidgetSyncService(WidgetSyncService(
                dominantColorExtractor: rig.container.dominantColorExtractor, modelContainer: rig.container.modelContainer,
                artworkCache: rig.container.artworkImageCache, coversDirectory: FileManager.default.temporaryDirectory,
                serverState: rig.container.serverState, playStateInterval: 0, defaults: defaults
            ))
            await rig.player.resume()
            await rig.player.widgetTask?.value
            #expect(widget()?.isPlaying == true)

            if stop {
                await rig.player.stop()
            } else {
                rig.state.currentRadio = try JSONDecoder().decode(
                    InternetRadioStation.self, from: Data(#"{"id": "r", "name": "R", "streamUrl": "http://127.0.0.1:9/r"}"#.utf8))
                await rig.player.handleAudioError(.other)
            }
            await rig.player.widgetTask?.value
            #expect(widget()?.isPlaying == false)
            await rig.player.stop()
        }
    }

    @Test("старт без звука: попытки кончились, вместо вечной крутилки пауза и слова")
    func silentStartEndsInPause() async throws {
        let rig = try makeRig(retries: [.zero, .zero])
        try await rig.player.play(tracks: rig.state.queue, startIndex: 1)

        await rig.player.lastStartWatch?.value

        #expect(rig.state.playbackState == .paused)
        #expect(!rig.state.isBuffering)
        #expect(rig.container.toastService.current != nil)
        // Первый запуск и повтор.
        #expect(await rig.resolver.asked == ["b", "b"])
        await rig.player.stop()
    }

    @Test("после молчаливого старта play просит песню заново")
    func playAfterSilentStartAsksAgain() async throws {
        let rig = try makeRig(retries: [.zero])
        try await rig.player.play(tracks: rig.state.queue, startIndex: 1)
        await rig.player.lastStartWatch?.value

        await rig.player.resume()

        #expect(await rig.resolver.asked == ["b", "b"])
        await rig.player.stop()
    }

    @Test("песня кончилась, следующей нет в телефоне: пауза, а не «играет» над тишиной")
    func endWithoutNextPauses() async throws {
        let rig = try makeRig(offline: ["b"])

        await rig.player.handleEndOfTrack()

        #expect(rig.state.playbackState == .paused)
        #expect(rig.state.currentIndex == 0)
        #expect(rig.container.toastService.current != nil)

        // Снова play: пробует именно следующую, кончившаяся не повторяется.
        await rig.player.resume()
        #expect(await rig.resolver.asked == ["b", "b"])
        #expect(rig.state.playbackState == .paused)
        #expect(rig.state.currentIndex == 0)
    }

    @Test("открыл без сети, песни нет в телефоне: play не притворяется, что играет")
    func coldStartOfflineDoesNotClaimToPlay() async throws {
        let rig = try makeRig(playback: .paused, offline: ["a"])

        await rig.player.resume()

        #expect(rig.state.playbackState != .playing)
        #expect(rig.container.toastService.current != nil)
    }

    @Test("«Дальше», которое не смогло, возвращает и место в песне")
    func failedSkipKeepsPosition() async throws {
        let rig = try makeRig(playback: .paused, offline: ["b"])

        await #expect(throws: CassetteError.self) { try await rig.player.skipToNext() }

        #expect(rig.state.currentIndex == 0)
        #expect(rig.state.position == 42)
    }

    @Test("поток оборвался с ошибкой: слова на экране, play с того же места")
    func errorIsToldAndPlayContinues() async throws {
        let rig = try makeRig(index: 1)

        await rig.player.handleAudioError(.other)
        #expect(rig.container.toastService.current != nil)

        await rig.player.resume()
        #expect(await rig.resolver.asked == ["b"])
        #expect(rig.state.position == 42)
        await rig.player.stop()
    }

    // MARK: Конец очереди и перемотка

    @Test("альбом кончился, добавил песню, play: играет добавленная")
    func playAfterEndGoesToAddedSong() async throws {
        let rig = try makeRig(index: 2)
        await rig.player.handleEndOfTrack()
        await rig.player.addToQueue(song("d"))

        await rig.player.resume()

        #expect(rig.state.currentTrack?.id == "d")
        await rig.player.stop()
    }

    @Test("альбом кончился, ничего не добавил: play с начала, как и было")
    func playAfterEndRestartsQueue() async throws {
        let rig = try makeRig(index: 2)
        await rig.player.handleEndOfTrack()

        await rig.player.resume()

        #expect(rig.state.currentTrack?.id == "a")
        await rig.player.stop()
    }

    @Test("альбом кончился, включил радио, пауза, play: альбом не включается вместо радио")
    func playAfterEndStaysOnRadio() async throws {
        let rig = try makeRig(index: 2)
        await rig.player.handleEndOfTrack()
        try await rig.player.playRadio(try JSONDecoder().decode(
            InternetRadioStation.self, from: Data(#"{"id": "r", "name": "R", "streamUrl": "http://127.0.0.1:9/r"}"#.utf8)))
        await rig.player.pause()

        await rig.player.resume()

        let asked = await rig.resolver.asked
        #expect(!asked.contains("a"))
        await rig.player.stop()
    }

    @Test("альбом кончился, отмотал назад, play: та же песня с этого места")
    func seekAfterEndKeepsTheSong() async throws {
        let rig = try makeRig(index: 2)
        await rig.player.handleEndOfTrack()
        await rig.player.seek(to: 100)

        await rig.player.resume()

        #expect(rig.state.currentTrack?.id == "c")
        #expect(rig.state.position == 100)
        await rig.player.stop()
    }

    @Test("перемотал до первого play: старт с нового места")
    func seekBeforeFirstPlayMovesTheStart() async throws {
        let rig = try makeRig(playback: .paused)
        rig.state.isPlaybackAvailable = false
        await rig.player.handleNetworkRestored()   // готовит песню с 0:42, как холодный запуск

        await rig.player.seek(to: 180)

        #expect(await rig.player.pendingStartPosition == 180)
    }

    // MARK: Перемешивание

    @Test("добавил песню вперемешку и выключил перемешивание: песня на месте")
    func addedSongSurvivesUnshuffle() async throws {
        let rig = try makeRig()
        await rig.player.toggleShuffle()
        await rig.player.playNext(song("d"))
        await rig.player.addToQueue(song("e"))

        await rig.player.toggleShuffle()

        #expect(rig.state.queue.map(\.id) == ["a", "d", "b", "c", "e"])
        #expect(!rig.state.isShuffled)
    }

    @Test("удалил песню вперемешку и выключил перемешивание: порядок вернулся, удалённой нет")
    func removedSongStaysRemovedAfterUnshuffle() async throws {
        let rig = try makeRig()
        await rig.player.toggleShuffle()
        let place = try #require(rig.state.queue.firstIndex { $0.id == "b" })
        await rig.player.removeFromQueue(at: place)

        await rig.player.toggleShuffle()

        #expect(rig.state.queue.map(\.id) == ["a", "c"])
    }

    // MARK: Скачанная из каталога (GET-01)

    @Test("докачалась, пока играет другая: встаёт сразу за ней, играющая не сбита, своего тоста у вставки нет")
    func fetchedSongGoesNext() async throws {
        let rig = try makeRig(index: 1)
        #expect(AppContainer.placeForFetched(in: rig.state) == .next)

        await rig.player.insertNext([song("new")])

        #expect(rig.state.queue.map(\.id) == ["a", "b", "new", "c"])
        #expect(rig.state.currentTrack?.id == "b" && rig.state.playbackState == .playing)
        #expect(rig.container.toastService.current == nil)
    }

    @Test("докачалась в тишине: играет сразу; под радио станцию не рвёт")
    func fetchedSongPlaysInSilenceAndSparesRadio() throws {
        #expect(AppContainer.placeForFetched(in: PlayerState()) == .alone)
        #expect(AppContainer.placeForFetched(in: try makeRig(playback: .paused).state) == .now)
        let radio = try makeRig().state
        radio.currentRadio = try JSONDecoder().decode(
            InternetRadioStation.self, from: Data(#"{"id": "r", "name": "R", "streamUrl": "http://127.0.0.1:9/r"}"#.utf8))
        #expect(AppContainer.placeForFetched(in: radio) == .libraryOnly)
    }

    @Test("докачалась на паузе: играет сразу, альбом остаётся за ней")
    func fetchedSongOnPauseKeepsTheAlbum() async throws {
        let rig = try makeRig(index: 1, playback: .paused)
        await rig.player.insertNext([song("new")])
        try await rig.player.skipToNext()
        #expect(rig.state.queue.map(\.id) == ["a", "b", "new", "c"] && rig.state.currentIndex == 2)
        await rig.player.stop()
    }

    // MARK: Волна после очереди (MEX-02)

    /// Песни, от которых плеер просил волну; пока `gate` закрыт, волна молчит.
    @MainActor
    private final class WaveProbe {
        var asked: [String] = []
        var gate: WaveGate?
    }

    private func answer(_ rig: Rig, _ outcome: WaveAfterQueue, held: Bool = false) async -> WaveProbe {
        let probe = WaveProbe()
        if held { probe.gate = WaveGate() }
        rig.state.continuesWithWave = true
        await rig.player.setWaveAfterQueue { song in
            probe.asked.append(song.id)
            await probe.gate?.pass()
            return outcome
        }
        return probe
    }

    @Test("альбом кончился: волна спрошена от последней песни; не ответила, стоим в конце")
    func endedQueueAsksTheWave() async throws {
        let rig = try makeRig(index: 2)
        let probe = await answer(rig, .unavailable)

        try await rig.player.skipToNext()
        await rig.player.waveAfterQueueTask?.value

        #expect(probe.asked == ["c"])
        #expect(rig.state.playbackState == .paused)
        #expect(rig.state.position == 300)
        await rig.player.stop()
    }

    @Test("волну после очереди не зовут: выключено, не конец, волна уже играет")
    func noWaveWhenNotWanted() async throws {
        let off = try makeRig(index: 2)
        let offProbe = await answer(off, .started)
        off.state.continuesWithWave = false
        try await off.player.skipToNext()
        #expect(offProbe.asked.isEmpty && off.state.playbackState == .paused)
        await off.player.stop()

        let middle = try makeRig(index: 1)
        let middleProbe = await answer(middle, .started)
        try await middle.player.skipToNext()
        #expect(middleProbe.asked.isEmpty && middle.state.currentIndex == 2)
        await middle.player.stop()

        let wave = try makeRig(index: 2)
        let waveProbe = await answer(wave, .started)
        await wave.player.setWavePlaying(true)
        try await wave.player.skipToNext()
        #expect(waveProbe.asked.isEmpty && wave.state.playbackState == .paused)
        await wave.player.stop()
    }

    @Test("пауза, пока волна отвечает: стоим в конце, поздний ответ ничего не меняет")
    func pauseEndsTheWait() async throws {
        let rig = try makeRig(index: 2)
        let probe = await answer(rig, .unavailable, held: true)
        try await rig.player.skipToNext()
        await probe.gate?.arrived()
        #expect(rig.state.playbackState == .loading)

        await rig.player.pause()
        #expect(rig.state.playbackState == .paused)

        rig.state.position = 10
        probe.gate?.open()
        await rig.player.waveAfterQueueTask?.value
        #expect(rig.state.position == 10)
        await rig.player.stop()
    }

    @Test("включил другую песню, пока волна отвечает: отказ волны её не глушит")
    func anotherSongEndsTheWait() async throws {
        let rig = try makeRig(index: 2)
        let probe = await answer(rig, .unavailable, held: true)
        try await rig.player.skipToNext()
        await probe.gate?.arrived()

        try await rig.player.play(tracks: [song("x")], startIndex: 0)
        probe.gate?.open()
        await rig.player.waveAfterQueueTask?.value

        #expect(rig.state.queue.map(\.id) == ["x"])
        #expect(rig.state.playbackState != .paused)
        await rig.player.stop()
    }

    @Test("включил волну сам, пока та отвечает: поздний отказ её не глушит")
    func anotherWaveEndsTheWait() async throws {
        let rig = try makeRig(index: 2)
        let probe = await answer(rig, .overtaken, held: true)
        try await rig.player.skipToNext()
        await probe.gate?.arrived()

        await rig.player.setWavePlaying(true)
        try await rig.player.play(tracks: [song("x"), song("y")], startIndex: 0)
        probe.gate?.open()
        await rig.player.waveAfterQueueTask?.value

        #expect(rig.state.queue.map(\.id) == ["x", "y"] && rig.state.currentIndex == 0)
        #expect(rig.state.playbackState != .paused)
        await rig.player.stop()
    }

    @Test("волна ответила, когда уже включили другое: её старт отменён; без этого он проходит", arguments: [true, false])
    func lateWaveDoesNotStart(isOvertaken: Bool) async throws {
        let rig = try makeRig(index: 2)
        let gate = WaveGate()
        rig.state.continuesWithWave = true
        let wave = [song("w")]
        await rig.player.setWaveAfterQueue { [player = rig.player] _ in
            await gate.pass()
            do {
                try await player.play(tracks: wave, startIndex: 0)
                return .started
            } catch {
                return .overtaken
            }
        }
        try await rig.player.skipToNext()
        await gate.arrived()
        if isOvertaken { try await rig.player.play(tracks: [song("x")], startIndex: 0) }
        gate.open()
        await rig.player.waveAfterQueueTask?.value

        #expect(rig.state.queue.map(\.id) == [isOvertaken ? "x" : "w"])
        #expect(rig.state.playbackState != .paused)
        await rig.player.stop()
    }

    @Test("хвост микса к играющей песне: пауза, место и добавленная следом песня остаются")
    func mixBehindTheSongAlreadyPlaying() async throws {
        let library = CoverTestLibraryService()
        let mix = [song("m1")]
        library.mix = { mix }
        let rig = try makeRig(library: library)
        try await rig.player.play(tracks: [song("x")], startIndex: 0)
        await rig.player.appendToQueue([song("added")])
        await rig.player.pause()
        rig.state.position = 42
        await rig.player.appendInstantMix(from: .song(id: "x"), behind: song("x"))
        await rig.player.mixTask?.value
        #expect(rig.state.queue.map(\.id) == ["x", "added", "m1"])
        #expect(rig.state.position == 42)
        #expect(rig.state.playbackState == .paused)
        await rig.player.stop()
    }

    @Test("Instant Mix включает песню с начала, даже если она одна в очереди (после радио звучит не она)")
    func mixStartsTheSongItself() async throws {
        let library = CoverTestLibraryService()
        library.mix = { [] }
        let rig = try makeRig(library: library)
        try await rig.player.play(tracks: [song("x")], startIndex: 0)
        rig.state.playbackState = .playing
        rig.state.position = 42
        try await rig.player.playInstantMix(from: .song(id: "x"), startingWith: song("x"))
        await rig.player.mixTask?.value
        #expect(rig.state.position == 0)
        await rig.player.stop()
    }

    @Test("микс альбома собрался, когда уже включили другое: музыка остаётся")
    func lateMixDoesNotReplaceNewMusic() async throws {
        let library = CoverTestLibraryService()
        let gate = WaveGate()
        let mix = [song("m1")]
        library.mix = { await gate.pass(); return mix }
        let rig = try makeRig(library: library)
        let start = Task { try await rig.player.playInstantMix(from: .album(id: "al"), startingWith: nil) }
        await gate.arrived()
        try await rig.player.play(tracks: [song("x")], startIndex: 0)
        gate.open()
        try await start.value
        #expect(rig.state.queue.map(\.id) == ["x"])
        await rig.player.stop()
    }

    @Test("«Пауза», пока ищется адрес следующей песни: прежняя не возвращается")
    func toggleWhileTheNextSongIsLookedUp() async throws {
        let rig = try makeRig(held: ["b"])
        let skip = Task { try await rig.player.skipToNext() }
        await rig.resolver.gate.arrived()
        #expect(rig.state.playbackState == .loading)
        await rig.player.togglePlayPause()
        #expect(rig.state.playbackState == .loading)
        rig.resolver.gate.open()
        try await skip.value
        #expect(rig.state.currentTrack?.id == "b")
        await rig.player.stop()
    }

    @Test("микс ещё собирается, песня кончилась: волна его не выбрасывает, он встаёт в очередь")
    func mixBeingBuiltComesBeforeTheWave() async throws {
        let library = CoverTestLibraryService()
        let gate = WaveGate()
        let mix = [song("m1")]
        library.mix = { await gate.pass(); return mix }
        let rig = try makeRig(library: library)
        let probe = await answer(rig, .started)

        try await rig.player.playInstantMix(from: .song(id: "x"), startingWith: song("x"))
        await gate.arrived()
        try await rig.player.skipToNext()
        #expect(probe.asked.isEmpty)

        gate.open()
        await rig.player.mixTask?.value
        #expect(rig.state.queue.map(\.id) == ["x", "m1"])
        await rig.player.stop()
    }

    @Test("добавил песню, пока волна отвечает: играет добавленная")
    func addedSongGoesBeforeTheWave() async throws {
        let rig = try makeRig(index: 2)
        let probe = await answer(rig, .overtaken, held: true)
        try await rig.player.skipToNext()
        await probe.gate?.arrived()

        await rig.player.insertNext([song("new")])
        probe.gate?.open()
        await rig.player.waveAfterQueueTask?.value

        #expect(rig.state.currentIndex == 3)
        #expect(await rig.resolver.asked.last == "new")
        await rig.player.stop()
    }

    #if os(iOS)
    // MARK: Чужой звук

    private func interruption(_ type: AVAudioSession.InterruptionType) -> Notification {
        Notification(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: type.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue
        ])
    }

    @Test("звонок на паузе: после отбоя музыка сама не включается")
    func callOnPauseLeavesPause() async throws {
        let rig = try makeRig(playback: .paused)

        await rig.player.handleAudioSessionInterruption(interruption(.began))
        await rig.player.handleAudioSessionInterruption(interruption(.ended))

        #expect(rig.state.playbackState == .paused)
        #expect(await rig.resolver.asked.isEmpty)
    }

    @Test("звонок, пока волна отвечает: посреди звонка она не включается")
    func callEndsTheWaitForTheWave() async throws {
        let rig = try makeRig(index: 2)
        let probe = await answer(rig, .unavailable, held: true)
        try await rig.player.skipToNext()
        await probe.gate?.arrived()

        await rig.player.handleAudioSessionInterruption(interruption(.began))
        #expect(rig.state.playbackState == .paused)

        rig.state.position = 10
        probe.gate?.open()
        await rig.player.waveAfterQueueTask?.value
        #expect(rig.state.position == 10)
        await rig.player.stop()
    }

    @Test("звонок посреди песни: после отбоя музыка возвращается")
    func callWhilePlayingResumes() async throws {
        let rig = try makeRig()

        await rig.player.handleAudioSessionInterruption(interruption(.began))
        await rig.player.handleAudioSessionInterruption(interruption(.ended))

        #expect(rig.state.playbackState == .playing)
        await rig.player.stop()
    }

    @Test("на iPhone громкостью правят кнопки телефона: плеер всегда на полной")
    func fullVolumeOnPhone() {
        #expect(PlayerService.persistedVolume() == 1)
    }
    #endif
}
