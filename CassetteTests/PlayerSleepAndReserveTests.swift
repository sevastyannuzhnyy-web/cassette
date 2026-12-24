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

// Таймер сна, запас песен в метро, песня «следующей» в ещё не пришедшую очередь, срок у виджета, «Играло».

/// Время идёт только от сна: каждый `sleep` двигает его сам, `onSleep` может задержать или подсмотреть.
private nonisolated final class SleepClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 0)
    private var count = 0
    private var hook: (@Sendable (Int) async -> Void)?

    var now: Date { lock.withLock { date } }
    func advance(_ seconds: Double) { lock.withLock { date += seconds } }
    func onSleep(_ hook: @escaping @Sendable (Int) async -> Void) { lock.withLock { self.hook = hook } }

    func sleep(_ duration: Duration) async {
        let (hook, number) = lock.withLock { count += 1; return (self.hook, count) }
        await hook?(number)
        advance(duration / .seconds(1))
    }
}

private nonisolated final class Volumes: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Float] = []
    func add(_ value: Float) { lock.withLock { values.append(value) } }
    var all: [Float] { lock.withLock { values } }
}

private actor Resolver: MediaResolverProtocol {
    private(set) var asked: [String] = []
    private let offline: Set<String>, held: Set<String>
    let gate = WaveGate()
    init(offline: Set<String>, held: Set<String>) {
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
        .stream(try #require(URL(string: "http://127.0.0.1:9/r")), customHeaders: [:])
    }
}

/// Помнит, про какие песни спросили; `held` ждёт ворот, как долгая загрузка.
private nonisolated final class ReserveCache: AudioStreamCacheProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String] = []
    private let cached: Set<String>, held: Set<String>
    let gate = WaveGate()
    var asked: [String] { lock.withLock { ids } }
    init(cached: Set<String>, held: Set<String>) {
        self.cached = cached
        self.held = held
    }
    var usedBytes: Int64 { 0 }
    var trackCount: Int { 0 }
    func cachedURL(forSongId songId: String, serverId: UUID) async -> URL? {
        lock.withLock { ids.append(songId) }
        if held.contains(songId) { await gate.pass() }
        return cached.contains(songId) ? URL(fileURLWithPath: "/tmp/\(songId)") : nil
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

private func song(_ id: String) -> DisplayableSong {
    DisplayableSong(
        id: id, title: id, artist: "Radiohead", albumId: nil, albumName: nil, artistId: nil,
        genre: nil, duration: 300, trackNumber: nil, isDownloaded: false, coverArtId: nil, audioFormat: nil,
        replayGainTrackGain: nil, replayGainTrackPeak: nil, replayGainAlbumGain: nil, replayGainAlbumPeak: nil,
        replayGainBaseGain: nil, replayGainFallbackGain: nil
    )
}

@MainActor
@Suite("Таймер сна, запас и очередь", .serialized)
struct PlayerSleepAndReserveTests {

    private struct Rig {
        let container: AppContainer
        let player: PlayerService
        let state: PlayerState
        let resolver: Resolver
        let cache: ReserveCache
        let clock: SleepClock
    }

    /// Песни a…f, играет a на 42-й секунде из 300.
    private func makeRig(
        playback: PlaybackState = .playing, offline: Set<String> = [], held: Set<String> = [],
        cached: Set<String> = [], heldCache: Set<String> = []
    ) throws -> Rig {
        let container = try AppContainer(inMemory: true)
        container.serverState.activeServer = ServerSnapshot(from: ServerConfig(
            displayName: "Test", baseURL: "http://127.0.0.1:9", username: "u", isActive: true))
        let state = PlayerState(), clock = SleepClock()
        let resolver = Resolver(offline: offline, held: held), cache = ReserveCache(cached: cached, held: heldCache)
        let player = PlayerService(
            state: state, mediaResolver: resolver, serverService: container.serverService,
            sessionService: container.sessionService, artworkImageCache: container.artworkImageCache,
            libraryService: container.libraryService, audioStreamCache: cache,
            downloadService: container.downloadService, cacheSettings: container.cacheSettings,
            replayGainSettings: container.replayGainSettings, crossfadeSettings: container.crossfadeSettings,
            toastService: container.toastService, statsService: container.statsService,
            listenBrainzService: container.listenBrainzService, startRetryDelays: [.seconds(3600)],
            now: { clock.now }, sleep: { await clock.sleep($0) }
        )
        state.queue = ["a", "b", "c", "d", "e", "f"].map(song)
        state.currentTrack = state.queue[0]
        state.duration = 300
        state.position = 42
        state.playbackState = playback
        return Rig(container: container, player: player, state: state, resolver: resolver, cache: cache, clock: clock)
    }

    private func at(_ rig: Rig, minutes: Double) -> SleepTimer { .at(rig.clock.now + minutes * 60) }

    private func radio() throws -> InternetRadioStation {
        try JSONDecoder().decode(
            InternetRadioStation.self, from: Data(#"{"id": "r", "name": "R", "streamUrl": "http://127.0.0.1:9/r"}"#.utf8))
    }

    // MARK: Таймер сна

    @Test("срок вышел: музыка стихает до паузы на своём месте, громкость возвращается")
    func timerFadesIntoPause() async throws {
        let rig = try makeRig(), volumes = Volumes(), player = rig.player
        rig.clock.onSleep { _ in volumes.add(player.audioPlayer.volume) }

        await player.setSleepTimer(at(rig, minutes: 30))
        #expect(rig.state.sleepTimer != nil)
        await player.sleepTimerTask?.value

        #expect(rig.clock.now >= Date(timeIntervalSince1970: 30 * 60 + 9))
        let fade = Array(volumes.all.dropFirst())
        #expect(fade.count > 50 && fade == fade.sorted(by: >) && (fade.last ?? 1) < 0.01)
        #expect(rig.state.playbackState == .paused)
        #expect(rig.state.position == 42 && rig.state.currentIndex == 0)
        #expect(rig.state.sleepTimer == nil)
        #expect(player.audioPlayer.volume == player.restoredVolume)
    }

    @Test("ручная пауза и новая песня таймер не сбрасывают, «Выключить» снимает")
    func timerOutlivesPauseAndNextSong() async throws {
        let rig = try makeRig(), gate = WaveGate()
        rig.clock.onSleep { _ in await gate.pass() }
        let timer = at(rig, minutes: 15)
        await rig.player.setSleepTimer(timer)

        await rig.player.pause()
        await rig.player.resume()
        try await rig.player.skipToNext()
        #expect(rig.state.sleepTimer == timer)

        let task = await rig.player.sleepTimerTask
        await rig.player.setSleepTimer(nil)
        #expect(rig.state.sleepTimer == nil && task?.isCancelled == true)
        gate.open()
        await task?.value
        #expect(rig.state.playbackState == .playing)
        await rig.player.stop()
    }

    @Test("срок вышел на паузе: таймер снят, а play после него просто играет")
    func expiredOnPauseDoesNotSilencePlay() async throws {
        let rig = try makeRig(), gate = WaveGate()
        rig.clock.onSleep { _ in await gate.pass() }
        try await rig.player.play(tracks: rig.state.queue, startIndex: 0)
        await rig.player.setSleepTimer(at(rig, minutes: 15))
        await rig.player.pause()
        rig.clock.advance(3600)

        await rig.player.resume()

        #expect(rig.state.sleepTimer == nil && rig.state.playbackState == .playing)
        gate.open()
        await rig.player.stop()

        let silent = try makeRig(playback: .paused)
        await silent.player.setSleepTimer(at(silent, minutes: 15))
        await silent.player.sleepTimerTask?.value
        #expect(silent.state.sleepTimer == nil && silent.state.playbackState == .paused)
    }

    @Test("пауза руками во время затихания: громкость на месте, таймер закончен")
    func pauseInsideTheFade() async throws {
        let rig = try makeRig(), gate = WaveGate()
        rig.clock.onSleep { if $0 == 100 { await gate.pass() } }
        await rig.player.setSleepTimer(at(rig, minutes: 15))
        let task = await rig.player.sleepTimerTask
        await gate.arrived()
        #expect(rig.player.audioPlayer.volume < rig.player.restoredVolume)

        await rig.player.pause()

        #expect(rig.state.sleepTimer == nil)
        gate.open()
        await task?.value
        #expect(rig.player.audioPlayer.volume == rig.player.restoredVolume)
    }

    @Test("«Конец песни» и конец песни посреди затихания: следующая не начинается, play ведёт к ней", arguments: [true, false])
    func endOfTrackStops(atEnd: Bool) async throws {
        let rig = try makeRig(), gate = WaveGate()
        rig.clock.onSleep { if $0 == 100 { await gate.pass() } }
        rig.state.repeatMode = atEnd ? .one : .off
        await rig.player.setSleepTimer(atEnd ? .endOfTrack : at(rig, minutes: 15))
        if !atEnd { await gate.arrived() }

        await rig.player.handleEndOfTrack()

        #expect(await rig.resolver.asked.isEmpty)
        #expect(rig.state.playbackState == .paused && rig.state.currentIndex == 0)
        #expect(rig.state.sleepTimer == nil)
        #expect(rig.player.audioPlayer.volume == rig.player.restoredVolume)
        gate.open()

        await rig.player.resume()
        #expect(rig.state.currentTrack?.id == "b")
        await rig.player.stop()
    }

    @Test("«Конец песни»: волна после очереди не начинается")
    func endOfTrackHoldsTheWave() async throws {
        let rig = try makeRig(), asked = Volumes()
        rig.state.currentIndex = 5
        rig.state.continuesWithWave = true
        await rig.player.setWaveAfterQueue { _ in asked.add(1); return .started }
        await rig.player.setSleepTimer(.endOfTrack)

        await rig.player.handleEndOfTrack()

        await rig.player.waveAfterQueueTask?.value
        #expect(asked.all.isEmpty && rig.state.playbackState == .paused)
    }

    @Test("«Конец песни»: плавный переход не начинает следующую")
    func endOfTrackHoldsTheCrossfade() async throws {
        let rig = try makeRig(), settings = rig.container.crossfadeSettings, before = settings.duration
        defer { settings.duration = before }
        settings.duration = 5
        await rig.player.crossfadeSettingsDidChange()
        rig.state.position = 297

        await rig.player.setSleepTimer(.endOfTrack)
        await rig.player.checkFadeOutThreshold()
        #expect(await !rig.player.isFadingOut)

        await rig.player.setSleepTimer(nil)
        await rig.player.checkFadeOutThreshold()
        #expect(await rig.player.isFadingOut)
        await rig.player.setSleepTimer(.endOfTrack)
        #expect(await !rig.player.isFadingOut)
    }

    @Test("радио: таймер по времени останавливает, «Конец песни» снят")
    func radioTimer() async throws {
        let rig = try makeRig()
        await rig.player.setSleepTimer(.endOfTrack)
        try await rig.player.playRadio(try radio())
        #expect(rig.state.sleepTimer == nil)

        await rig.player.setSleepTimer(at(rig, minutes: 15))
        await rig.player.sleepTimerTask?.value
        #expect(rig.state.playbackState == .paused && rig.state.currentRadio != nil)
        await rig.player.stop()
    }

    @Test("радио не играет с громкостью прошлой песни")
    func radioDropsTheTrackGain() async throws {
        let rig = try makeRig(), gain = ReplayGainService()
        await rig.player.setReplayGainService(gain)
        await gain.apply(
            track: DisplayableSong(
                id: "a", title: "a", artist: nil, albumId: nil, albumName: nil, artistId: nil,
                genre: nil, duration: 300, trackNumber: nil, isDownloaded: false, coverArtId: nil, audioFormat: nil,
                replayGainTrackGain: -7, replayGainTrackPeak: nil, replayGainAlbumGain: nil, replayGainAlbumPeak: nil,
                replayGainBaseGain: nil, replayGainFallbackGain: nil
            ),
            config: ReplayGainConfig(enabled: true, mode: .track, preAmp: 0, preventClipping: false)
        )
        #expect(await gain.level == -7)
        try await rig.player.playRadio(try radio())
        #expect(await gain.level == 0)
        await rig.player.stop()
    }

    #if os(iOS)
    @Test("срок вышел во время звонка: музыка после него не возвращается")
    func callAcrossTheTimer() async throws {
        let rig = try makeRig(), gate = WaveGate()
        rig.clock.onSleep { _ in await gate.pass() }
        func interruption(_ type: AVAudioSession.InterruptionType) -> Notification {
            Notification(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
                AVAudioSessionInterruptionTypeKey: type.rawValue,
                AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue
            ])
        }
        await rig.player.setSleepTimer(at(rig, minutes: 15))
        await rig.player.handleAudioSessionInterruption(interruption(.began))
        rig.clock.advance(3600)

        await rig.player.handleAudioSessionInterruption(interruption(.ended))

        #expect(rig.state.playbackState == .paused && rig.state.sleepTimer == nil)
        gate.open()
    }
    #endif

    @Test("в меню остаток вверх до минуты")
    func timerTitle() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(SleepTimerMenu.title(nil, at: now) == "Таймер сна")
        #expect(SleepTimerMenu.title(.at(now + 61), at: now) == "Таймер сна: 2 мин")
        #expect(SleepTimerMenu.title(.at(now - 5), at: now) == "Таймер сна: 1 мин")
        #expect(SleepTimerMenu.title(.endOfTrack, at: now) == "Таймер сна: конец песни")
    }

    // MARK: Запас

    @Test("в запас идут три ближайшие песни по порядку")
    func reserveIsThreeDeep() async throws {
        let rig = try makeRig(cached: ["b"])
        await rig.player.checkPrefetchThreshold()
        await rig.player.prefetchTask?.value
        #expect(rig.cache.asked == ["b", "c", "d"])

        await rig.player.checkPrefetchThreshold()
        await rig.player.prefetchTask?.value
        #expect(rig.cache.asked == ["b", "c", "d"])
    }

    @Test("запас не глубже, чем вместит кэш вместе с играющей песней",
          arguments: [(1, 1), (2, 1), (3, 2), (4, 3), (10, 3)])
    func reserveFitsTheCache(limit: Int, depth: Int) {
        #expect(PlayerService.prefetchDepth(cacheLimit: limit) == depth)
    }

    @Test("вернулся Wi-Fi: запас качается сразу, а не со следующей песни")
    func reserveStartsWhenWiFiIsBack() async throws {
        let rig = try makeRig()
        let allowed = rig.container.cacheSettings.cacheOverCellular
        defer { rig.container.cacheSettings.cacheOverCellular = allowed }
        rig.container.cacheSettings.cacheOverCellular = false
        rig.container.serverState.isExpensive = true
        await rig.player.checkPrefetchThreshold()
        await rig.player.prefetchTask?.value
        #expect(rig.cache.asked.isEmpty)

        rig.container.serverState.isExpensive = false
        await rig.player.checkPrefetchThreshold()
        await rig.player.prefetchTask?.value
        #expect(rig.cache.asked == ["b", "c", "d"])
    }

    @Test("очередь сменилась: ненужная загрузка брошена, нужная продолжается")
    func queueChangeDropsOnlyWhatIsNotNeeded() async throws {
        let rig = try makeRig(heldCache: ["b"])
        await rig.player.checkPrefetchThreshold()
        await rig.cache.gate.arrived()
        let first = await rig.player.prefetchTask

        await rig.player.removeFromQueue(at: 2)
        await rig.player.checkPrefetchThreshold()
        #expect(first?.isCancelled == false)

        await rig.player.removeFromQueue(at: 1)
        await rig.player.checkPrefetchThreshold()
        #expect(first?.isCancelled == true)

        rig.cache.gate.open()
        await first?.value
        await rig.player.prefetchTask?.value
        #expect(rig.cache.asked == ["b", "d", "e", "f"])
    }

    @Test("включилась следующая: загрузка песни за ней не начинается заново")
    func reserveSurvivesTheNextSong() async throws {
        let rig = try makeRig(cached: ["b"], heldCache: ["c"])
        await rig.player.checkPrefetchThreshold()
        await rig.cache.gate.arrived()
        let task = await rig.player.prefetchTask

        try await rig.player.skipToNext()

        #expect(task?.isCancelled == false)
        #expect(await rig.player.prefetchingSongId == "c")
        rig.cache.gate.open()
        await task?.value
        #expect(rig.cache.asked == ["b", "c", "d"])
        await rig.player.stop()
    }

    @Test("нет сети, следующей нет в телефоне: играет ближайшая из запаса")
    func offlineEndGoesToTheReserve() async throws {
        let rig = try makeRig(offline: ["b", "c", "e", "f"], cached: ["d"])

        await rig.player.handleEndOfTrack()

        #expect(rig.state.currentTrack?.id == "d" && rig.state.currentIndex == 3)
        #expect(rig.state.playbackState == .playing)
        #expect(rig.container.toastService.current == nil)
        await rig.player.stop()
    }

    // MARK: «Следующей» в очередь, которая ещё грузится

    @Test("докачалась, пока грузится другая очередь: следующая в ней")
    func nextGoesToTheQueueThatWins() async throws {
        let rig = try makeRig(held: ["x"])
        let play = Task { try await rig.player.play(tracks: [song("x"), song("y")], startIndex: 0) }
        await rig.resolver.gate.arrived()
        #expect(AppContainer.placeForFetched(in: rig.state) == .next)
        await rig.player.insertNext([song("new")])

        rig.resolver.gate.open()
        try await play.value

        #expect(rig.state.queue.map(\.id) == ["x", "new", "y"])
        await rig.player.stop()
    }

    @Test("другая очередь не включилась: песня следующая в прежней")
    func nextStaysWhenTheNewQueueFails() async throws {
        let rig = try makeRig(offline: ["x"], held: ["x"])
        let play = Task { try await rig.player.play(tracks: [song("x")], startIndex: 0) }
        await rig.resolver.gate.arrived()
        await rig.player.insertNext([song("new")])

        rig.resolver.gate.open()
        await #expect(throws: (any Error).self) { try await play.value }

        #expect(rig.state.queue.map(\.id).prefix(3) == ["a", "new", "b"])
        await rig.player.stop()
    }

    @Test("первая очередь ещё грузится, а она вперемешку: песня не обгоняет её и не пропадает без перемешивания")
    func nextIntoTheFirstShuffledQueue() async throws {
        let rig = try makeRig(held: ["x", "y"])
        rig.state.queue = []
        rig.state.currentTrack = nil
        let play = Task { try await rig.player.playShuffled(tracks: [song("x"), song("y")]) }
        await rig.resolver.gate.arrived()
        #expect(AppContainer.placeForFetched(in: rig.state) == .next)
        await rig.player.insertNext([song("new")])

        rig.resolver.gate.open()
        try await play.value

        #expect(rig.state.queue.count == 3 && rig.state.queue[1].id == "new" && rig.state.isShuffled)
        await rig.player.toggleShuffle()
        #expect(Set(rig.state.queue.map(\.id)) == ["x", "y", "new"])
        await rig.player.stop()
    }

    // MARK: Виджет

    @Test("виджет знает, когда песня кончится; перемотка и повтор двигают срок, у радио его нет")
    func widgetDeadline() async throws {
        let rig = try makeRig(), suite = "sleep-widget-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        await rig.player.setWidgetSyncService(WidgetSyncService(
            dominantColorExtractor: rig.container.dominantColorExtractor, modelContainer: rig.container.modelContainer,
            artworkCache: rig.container.artworkImageCache, coversDirectory: FileManager.default.temporaryDirectory,
            serverState: rig.container.serverState, playStateInterval: 0, defaults: defaults
        ))
        func written() async throws -> SharedNowPlayingState {
            await rig.player.widgetTask?.value
            let data = try #require(defaults.data(forKey: SharedStorageKey.nowPlayingState.rawValue))
            return try JSONDecoder().decode(SharedNowPlayingState.self, from: data)
        }

        await rig.player.seek(to: 100)
        let state = try await written()
        #expect(state.endsAt == rig.clock.now + 230)
        #expect(state.isPlaying(at: rig.clock.now + 229) && !state.isPlaying(at: rig.clock.now + 230))
        #expect(state.stopDate(after: rig.clock.now) == state.endsAt)

        // Повтор той же песни: позиция снова в начале.
        rig.state.position = 0
        await rig.player.syncWidgetIfEndMoved()
        #expect(try await written().endsAt == rig.clock.now + 330)

        rig.state.currentTrack = nil
        rig.state.currentRadio = try radio()
        await rig.player.resume()
        let live = try await written()
        #expect(live.isPlaying && live.endsAt == nil && live.isPlaying(at: .distantFuture))
        await rig.player.stop()
    }

    @Test("запись старой версии без срока читается")
    func oldWidgetStateReads() throws {
        let state = try JSONDecoder().decode(
            SharedNowPlayingState.self, from: Data(#"{"isPlaying": true, "lastUpdated": 0}"#.utf8))
        #expect(state.endsAt == nil && state.isPlaying(at: .distantFuture))
    }

    // MARK: «Играло»

    @Test("«Играло»: только то, что включалось в этой очереди, и на своём месте")
    func playedSongs() async throws {
        let rig = try makeRig()
        let album = ["1", "2", "3", "4", "5"].map(song)
        try await rig.player.play(tracks: album, startIndex: 2)
        #expect(rig.state.played.isEmpty)

        try await rig.player.skipToNext()
        try await rig.player.skipToNext()
        #expect(rig.state.played.map(\.song.id) == ["3", "4"])
        #expect(rig.state.played.map(\.index) == [2, 3])

        try await rig.player.play(tracks: [song("z")], startIndex: 0)
        try await rig.player.play(tracks: album, startIndex: 4)
        #expect(rig.state.played.isEmpty)
        await rig.player.stop()
    }
}
