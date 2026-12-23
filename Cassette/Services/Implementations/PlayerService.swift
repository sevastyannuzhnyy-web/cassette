// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import Foundation
import AudioStreaming
import SwiftSonic
import OSLog

#if os(iOS)
import AVFAudio
#endif

nonisolated enum CrossfadePhase: Sendable {
    case fadeOut
    case fadeIn
}

actor PlayerService: PlayerServiceProtocol {
    nonisolated let state: PlayerState

    private let mediaResolver: any MediaResolverProtocol
    private let serverService: any ServerServiceProtocol
    private let sessionService: PlaybackSessionService
    private let artworkImageCache: ArtworkImageCache
    private let libraryService: any LibraryServiceProtocol
    private let audioStreamCache: any AudioStreamCacheProtocol
    private let downloadService: any DownloadServiceProtocol
    private let cacheSettings: CacheSettings
    private let replayGainSettings: ReplayGainSettings
    private let crossfadeSettings: CrossfadeSettings
    private var crossfadeConfig = CrossfadeConfig(duration: 0, disableForGapless: true)
    private var nowPlayingService: (any NowPlayingServiceProtocol)?
    private var widgetSyncService: WidgetSyncService?
    private(set) var widgetTask: Task<Void, Never>?
    /// When the widget thinks the song ends. A killed app says no goodbye, so past it, with some grace
    /// for a late next song, the widget stops claiming to play.
    private var widgetSongEnd: Date?
    nonisolated static let widgetEndGrace: TimeInterval = 30
    private var replayGainService: ReplayGainService?
    private let toastService: ToastService
    private let statsService: StatsService
    private let listenBrainzService: ListenBrainzService

    // AudioStreaming — single instance for the session lifetime.
    // nonisolated(unsafe): constant references; AudioPlayer has its own internal queue.
    // internal: tests read its volume
    nonisolated(unsafe) let audioPlayer: AudioPlayer
    private let audioDelegate: AudioStreamingDelegate
    private var progressTask: Task<Void, Never>?
    /// Serialises reports so a rapid pause/resume or stop/start transition cannot arrive out of order.
    private var playbackReportTask: Task<Void, Never>?
    /// Pending seek + optional pause applied once the player first reaches `.playing`.
    /// Used for session restoration and end-of-queue rewind.
    private var pendingRestoreInfo: (seekTime: Double, pause: Bool)?
    /// Where the song that has not started yet will start. Readable by tests.
    var pendingStartPosition: Double? { pendingRestoreInfo?.seekTime }
    /// Source of the currently playing track; kept for repeat-one replay.
    private var currentSource: MediaSource?
    /// The queue Smart Shuffle replaced, kept so leaving the mode can put it back.
    /// Actor-private like `originalQueueOrder`: a snapshot of `@Observable` state does not belong
    /// inside that state, where writing it back would feed observation into itself.
    private var smartShuffleSnapshot: SmartShuffleSnapshot?
    private var liveStreamStallTask: Task<Void, Never>?

    private var audioSessionConfigured: Bool
    #if os(iOS)
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    /// Stored so pause()/stop() can cancel it before calling setActive(false),
    /// preventing a stale retry from reactivating the session after the user stops.
    private var sessionActivationRetryTask: Task<Void, Never>?
    /// True when the current interruption began because the output route was disconnected
    /// (AirPods in case). Per Apple guidance, never auto-resume after such an interruption
    /// — resuming would route playback to the built-in speaker.
    private var interruptionWasRouteDisconnect = false
    /// Diagnostics only (AudioSessionLog): observers that log and never react, and whether a `.began` is still
    /// waiting for its `.ended`. Nothing reads either to decide playback behavior.
    private var diagnosticObservers: [NSObjectProtocol] = []
    private var diagnosticInterruptionOpen = false
    /// The interruption stopped our sound, so its end may bring it back. A music already on pause stays there.
    private var interruptedWhilePlaying = false
    #endif

    private var isHandlingEndOfTrack = false
    /// True when playback stopped cleanly at the END of the queue (repeat off). `resume()` reads this to go to the
    /// next track, or restart from track 0 when there is none, instead of replaying the last track (which would hit EOF and re-stop — the mini-loop).
    /// Cleared by any real playback start (`play`) and by a seek.
    private var stoppedAtEndOfQueue = false
    /// True during the URL-resolution phase of session restore (prepareCurrentTrackForRestoration).
    /// Blocks handleEndOfTrack() and handleNetworkRestored() during that window.
    private var isRestoringSession = false
    /// Stored handle for the 150 ms deferred-pause task during session restore.
    /// Cancelled by resume() if the user taps play before the pause fires.
    private var restorePauseTask: Task<Void, Never>?
    /// True while the player is muted for the restore seek window (150 ms).
    /// Ensures volume is restored whether the pause fires or the user taps play first.
    private var isMutedForRestore = false
    /// Last saved volume from UserDefaults, defaulting to 0.7 when the key was never written.
    /// setVolume() never persists 0, so a missing key and an intentional-0 are indistinguishable
    /// here — using 0.7 as the initial default is correct.
    /// iOS has no volume slider of its own: the hardware buttons rule, so the player stays at full.
    nonisolated static func persistedVolume() -> Float {
        #if os(iOS)
        return 1
        #else
        guard UserDefaults.standard.object(forKey: "cassette.lastVolume") != nil else { return 0.7 }
        return Float(UserDefaults.standard.double(forKey: "cassette.lastVolume"))
        #endif
    }
    nonisolated var restoredVolume: Float { Self.persistedVolume() }
    private var positionSaveTask: Task<Void, Never>?
    private var lastServerQueueSaveAt = Date.distantPast
    private var isCheckingRemoteContinuation = false
    /// Task reserved for the playing-now notification. Cancelled on track change.
    private var playingNowTask: Task<Void, Never>?
    private var detector = ScrobbleThresholdDetector()
    /// Task scheduled to download and cache the current track at +30s of playback.
    /// Cancelled when track changes via cancelPendingCacheDownload().
    private var cacheDownloadTask: Task<Void, Never>?
    private let cacheSession: URLSession
    /// Puts the next songs of the queue into cache one by one, a few seconds into the current one, so
    /// «Дальше» and the crossfade do not wait for the network and a tunnel does not stop the music.
    /// Readable by tests.
    private(set) var prefetchTask: Task<Void, Never>?
    /// Bumped by every play(); a play whose number is no longer current does not start audio.
    private var playRequest = 0
    /// The new queue's `playRequest` until its first song can start; the songs to play next wait for it.
    private var loadingQueueRequest: Int?
    private var songsForLoadingQueue: [DisplayableSong] = []
    /// The next songs the prefetch was planned for while the current one plays; empty after a track change.
    private var prefetchPlan: [String] = []
    /// Planned songs whose turn has not come yet.
    private var prefetchQueue: [DisplayableSong] = []
    private(set) var prefetchingSongId: String?
    private let prefetchSession: URLSession
    /// Fade-out task running during the crossfade window at the end of the current track.
    private var fadeOutTask: Task<Void, Never>?
    /// Fade-in task running at the start of the next track after a crossfade.
    private var fadeInTask: Task<Void, Never>?
    /// True while a crossfade fade-out is in progress; guards checkFadeOutThreshold against re-entry.
    private(set) var isFadingOut = false
    /// Waits for the sleep timer's date and fades the music out. Tests await it, not the clock.
    private(set) var sleepTimerTask: Task<Void, Never>?
    /// The sleep timer is fading the music out; whoever stops the music first ends the fade.
    private var isSleepFading = false
    private let sleepFadeDuration: Duration
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    // Saved before a shuffle activation; nil when shuffle is off.
    private var originalQueueOrder: [DisplayableSong]?
    /// The wave plays: it refills its own queue, and its end is not the end of an album.
    private var isWavePlaying = false
    /// Goes on with the wave after the last song (MEX-02); the wave itself lives in WaveModel.
    private var waveAfterQueue: (@MainActor (DisplayableSong) async -> WaveAfterQueue)?
    /// The `playRequest` of the wait for that wave; a pause, a stop, the radio or another song ends the wait.
    private var waveWait: Int?
    /// Set inside that wave's own start: any other play ends the wait, this one belongs to it.
    /// Tasks the wave leaves behind inherit it, so it counts only until the answer is in (`openWaveAnswer`).
    @TaskLocal private static var waveAnswer: Int?
    private var openWaveAnswer: Int?
    /// The song an Instant Mix is being built behind: its end is not the end of the queue yet.
    private var mixSeedId: String?
    /// The build itself: tests await it, not the clock.
    private(set) var mixTask: Task<Void, Never>?
    /// The wait itself: tests await it, not the clock.
    private(set) var waveAfterQueueTask: Task<Void, Never>?

    /// Wall-clock time when the current track first started (used as event timestamp). Nil before first track.
    private var trackPlayStartDate: Date?
    /// Seconds of actual (non-paused) playback accumulated for the current track.
    private var accumulatedPlayedSeconds: TimeInterval = 0
    /// Wall-clock start of the current play segment; nil when paused or stopped.
    private var currentPlaySegmentStart: Date?
    /// Set to true by handleEndOfTrack before a natural completion transition; reset after recording.
    private var wasTrackCompletedNaturally: Bool = false
    /// How long playback may wait for sound before `state.isBuffering` shows it: a cached or fast
    /// start stays below it, so the spinner does not flash.
    private let bufferingIndicatorDelay: Duration
    /// Playback is on and waiting for sound (start, skip, underrun); cleared when the engine plays or stops.
    private var isAwaitingSound = false
    /// Numbers each wait, so a late timer of a closed wait cannot show the next one early.
    private var soundWait = 0
    /// Raises `state.isBuffering` once the wait outlasts `bufferingIndicatorDelay`. Readable by tests.
    private(set) var bufferingTask: Task<Void, Never>?
    /// Number of the newest engine state the wait has followed (see `handleAudioStateChanged`).
    private var lastEngineChange = 0
    /// The song started last has been heard. Until then a pause and play start it over.
    private var hasSounded = false
    /// How long a song's start may stay silent before each new attempt; after the last one it stops.
    /// The engine swallows a failed first request, so without this a start in a dead zone waits forever.
    private let startRetryDelays: [Duration]
    /// Watches the start of a song until its sound; nil once it sounded or the attempts ran out.
    private var startWatchdogTask: Task<Void, Never>?
    /// The same task, kept after giving up: tests await it to the last line, the message included.
    private(set) var lastStartWatch: Task<Void, Never>?

    init(
        state: PlayerState,
        mediaResolver: any MediaResolverProtocol,
        serverService: any ServerServiceProtocol,
        sessionService: PlaybackSessionService,
        artworkImageCache: ArtworkImageCache,
        libraryService: any LibraryServiceProtocol,
        audioStreamCache: any AudioStreamCacheProtocol,
        downloadService: any DownloadServiceProtocol,
        cacheSettings: CacheSettings,
        replayGainSettings: ReplayGainSettings,
        crossfadeSettings: CrossfadeSettings,
        toastService: ToastService,
        statsService: StatsService,
        listenBrainzService: ListenBrainzService,
        bufferingIndicatorDelay: Duration = .milliseconds(300),
        startRetryDelays: [Duration] = [.seconds(15), .seconds(15), .seconds(20)],
        sleepFadeDuration: Duration = .seconds(10),
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.state = state
        self.sleepFadeDuration = sleepFadeDuration
        self.now = now
        self.sleep = sleep
        self.startRetryDelays = startRetryDelays
        self.bufferingIndicatorDelay = bufferingIndicatorDelay
        self.mediaResolver = mediaResolver
        self.serverService = serverService
        self.sessionService = sessionService
        self.artworkImageCache = artworkImageCache
        self.libraryService = libraryService
        self.audioStreamCache = audioStreamCache
        self.downloadService = downloadService
        self.cacheSettings = cacheSettings
        self.replayGainSettings = replayGainSettings
        self.crossfadeSettings = crossfadeSettings
        self.toastService = toastService
        self.statsService = statsService
        self.listenBrainzService = listenBrainzService
        let cacheConfig = URLSessionConfiguration.default
        cacheConfig.timeoutIntervalForRequest = 30
        cacheConfig.timeoutIntervalForResource = 30
        self.cacheSession = ServerSession.make(cacheConfig)

        let prefetchConfig = URLSessionConfiguration.default
        prefetchConfig.timeoutIntervalForRequest = 30
        prefetchConfig.timeoutIntervalForResource = 300
        prefetchConfig.networkServiceType = .background
        self.prefetchSession = ServerSession.make(prefetchConfig)

        // Post the audio category here rather than on first play: taking it out of the
        // playback path is what stops a failure from being retried on every track transition.
        // Activation stays in `configureAudioSessionIfNeeded` — see `postPlaybackCategory`.
        //
        // Assigned exactly once, and the property declares no default so that this counts as
        // initialisation. An actor's initializer is nonisolated, so assigning an isolated
        // property again once `self` is fully formed is an error in the Swift 6 language mode.
        #if os(iOS)
        audioSessionConfigured = Self.postPlaybackCategory()
        #else
        audioSessionConfigured = false
        #endif

        let playerConfig = AudioPlayerConfiguration(
            flushQueueOnSeek: true,
            bufferSizeInSeconds: 20,
            secondsRequiredToStartPlaying: 1,
            gracePeriodAfterSeekInSeconds: 0.5,
            secondsRequiredToStartPlayingAfterBufferUnderrun: 1,
            enableLogs: false
        )
        let player = AudioPlayer(configuration: playerConfig)
        // A freshly created player defaults to full volume; seed it with the saved level so the very
        // first track after a cold launch honours a low volume slider instead of blasting at 1.0.
        player.volume = Self.persistedVolume()
        let delegate = AudioStreamingDelegate()
        self.audioPlayer = player
        self.audioDelegate = delegate
        // Wire delegate after all stored properties are initialised.
        delegate.service = self
        player.delegate = delegate
    }

    /// Call from AppContainer after both PlayerService and NowPlayingService are created.
    func setNowPlayingService(_ service: any NowPlayingServiceProtocol) {
        nowPlayingService = service
    }

    func setWidgetSyncService(_ service: WidgetSyncService) {
        widgetSyncService = service
    }

    func setReplayGainService(_ service: ReplayGainService) async {
        replayGainService = service
        await service.attach(to: audioPlayer)
    }

    // MARK: - Play

    func play(tracks: [DisplayableSong], startIndex: Int) async throws {
        try await play(tracks: tracks, startIndex: startIndex, shuffledFrom: nil)
    }

    /// Plays `tracks` shuffled and marks the session shuffled in one step, so the queue toggle
    /// reflects ON immediately. The original (unshuffled) order is recorded in `originalQueueOrder`
    /// (so the toggle can restore it) only AFTER `play` commits the new queue — a failed start
    /// (e.g. server unavailable, which throws before any mutation) must leave the existing
    /// session's shuffle state untouched, and `originalQueueOrder` is only ever consistent with the
    /// live queue once playback has actually taken it.
    func playShuffled(tracks: [DisplayableSong]) async throws {
        guard !tracks.isEmpty else { return }
        try await play(tracks: SameSong.spreadingAdjacent(tracks.shuffled(), song: \.sameSong), startIndex: 0, shuffledFrom: tracks)
    }

    /// `position`: where the song starts, for a song that is started over in the middle.
    private func play(
        tracks: [DisplayableSong], startIndex: Int, shuffledFrom original: [DisplayableSong]?, from position: TimeInterval = 0
    ) async throws {
        guard tracks.indices.contains(startIndex) else { return }
        // The wave answers a wait that is over: something else was started meanwhile.
        let isWaveAnswer = Self.waveAnswer != nil && Self.waveAnswer == openWaveAnswer
        if isWaveAnswer, waveWait != openWaveAnswer || waveWait != playRequest { throw CancellationError() }
        // Newest play wins: a request overtaken by a later one (fast taps on next/previous) stops
        // before it starts audio, so the sound always matches the last tap.
        playRequest &+= 1
        let request = playRequest
        if !isWaveAnswer { waveWait = nil }

        // Resolve the target server BEFORE mutating any queue/shuffle state, so an early failure
        // leaves the current session fully intact (no half-applied shuffle/smart-shuffle flags).
        guard let serverId = await MainActor.run(body: { serverService.state.activeServer?.id }) else {
            await MainActor.run { state.playbackState = .error(.serverNotConfigured) }
            throw CassetteError.serverNotConfigured
        }

        let before = await MainActor.run {
            (queue: state.queue, index: state.currentIndex, hasRadio: state.currentRadio != nil, playback: state.playbackState)
        }
        let isNewQueue = tracks.map(\.id) != before.queue.map(\.id)
        if request == playRequest { loadingQueueRequest = isNewQueue ? request : nil }
        await MainActor.run {
            if !isNewQueue {
                state.queue = tracks
                state.currentIndex = startIndex
            }
            state.playbackState = .loading
        }
        beginAwaitingSound()

        let song = tracks[startIndex]
        let source: MediaSource
        do {
            source = try await mediaResolver.resolve(songId: song.id, serverId: serverId)
        } catch {
            // Overtaken by a newer play: its song must not be stopped by this one's failure.
            guard request == playRequest else { return }
            _ = await endAwaitingSound()
            let hadSession = before.hasRadio || before.queue.indices.contains(before.index)
            let isAudible = hadSession && (before.playback == .playing || before.playback == .paused)
            await MainActor.run {
                // A skip has already claimed its index and rolls it back itself.
                if isAudible, isNewQueue || before.index != startIndex {
                    if !isNewQueue { state.currentIndex = before.index }
                    state.playbackState = before.playback
                } else {
                    state.playbackState = (error as? CassetteError).map(PlaybackState.error) ?? .idle
                }
            }
            await insertSongsForLoadingQueue(request)
            throw error
        }

        guard request == playRequest else {
            Logger.player.info("[TRANSITION] play of '\(song.id, privacy: .public)' superseded before start")
            return
        }
        stoppedAtEndOfQueue = false
        // A new queue takes the place of the one that sounds only once its song can start: whoever watches
        // the queue (the wave) must not lose it to a song that is not in the phone.
        // Reset shuffle only here, not on internal skips (skipToNext/skipToPrevious pass state.queue
        // unchanged, so IDs match). `original` makes this the shuffle entry point: the new queue is
        // already shuffled, so adopt isShuffled=true and the order it was shuffled from.
        if isNewQueue { originalQueueOrder = original }
        await MainActor.run {
            if state.currentRadio != nil {
                Logger.player.debug("Ending live stream session — switching to queue playback")
            }
            state.currentRadio = nil
            guard isNewQueue else { return }
            state.startedIds.formIntersection(tracks.map(\.id))
            state.queue = tracks
            state.currentIndex = startIndex
            state.isShuffled = original != nil
            if state.isSmartShuffleActive {
                state.isSmartShuffleActive = false
                Logger.player.debug("Ending Smart Shuffle session — starting new explicit queue")
            }
        }
        await insertSongsForLoadingQueue(request)
        await startPlayback(song: song, source: source, serverId: serverId, request: request, from: position)
    }

    /// The queue is settled: the songs asked for «next» while it was loading go right after its first song.
    private func insertSongsForLoadingQueue(_ request: Int) async {
        guard request == playRequest else { return }
        loadingQueueRequest = nil
        let songs = songsForLoadingQueue
        songsForLoadingQueue = []
        if !songs.isEmpty { await insertNext(songs) }
    }

    /// `request`: the play() call this start belongs to; nil for starts that are not play() requests.
    private func startPlayback(
        song: DisplayableSong, source: MediaSource, serverId: UUID, request: Int? = nil, from position: TimeInterval = 0
    ) async {
        // Record the previous track before transitioning (state.currentTrack still holds it here).
        await recordCurrentTrackPlayback(trigger: wasTrackCompletedNaturally ? "track_completed" : "user_skipped")
        wasTrackCompletedNaturally = false
        resetTrackAccumulator(isPlaying: true)

        // Cancel any pending +30s scrobble, cache download, and prefetch from the previous track.
        cancelPendingScrobble()
        cancelPendingCacheDownload()
        await dropStalePrefetch()
        // Capture crossfade intent before cancelling fade tasks.
        // Manual cancel here (without volume restore) — volume is set explicitly below.
        let shouldFadeIn = isFadingOut && crossfadeConfig.duration > 0
        fadeOutTask?.cancel(); fadeOutTask = nil
        fadeInTask?.cancel(); fadeInTask = nil
        isFadingOut = false

        let config = await MainActor.run { replayGainSettings.config }
        await replayGainService?.apply(track: song, config: config)

        let songId = song.id
        Task { [libraryService] in
            await libraryService.scrobble(songId: songId, submission: false)
        }
        playingNowTask = Task { [listenBrainzService, weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            let stillActive = await MainActor.run { self.state.playbackState == .playing && self.state.currentTrack?.id == song.id }
            guard stillActive else { return }
            await listenBrainzService.notifyTrackStarted(song: song)
        }
        // Schedule cache download for stream sources only. Same +30s threshold as scrobble.
        // Phase 3: reads cacheSettings for format and cellular policy.
        if case .stream(let streamURL, let customHeaders) = source {
            let authRevision = AuthGate.shared.revision
            // Capture settings at task-creation time — in-flight tasks use values from when they were scheduled.
            let (allowCellular, cacheFormat) = await MainActor.run {
                (cacheSettings.cacheOverCellular, cacheSettings.cacheFormat)
            }

            let cacheStreamURL: URL?
            if cacheFormat == .matchStream {
                cacheStreamURL = streamURL
            } else {
                cacheStreamURL = (try? await serverService.makeSwiftSonicClient())?.streamURL(
                    id: songId,
                    maxBitRate: cacheFormat.subsonicMaxBitRate,
                    format: cacheFormat.subsonicFormat
                )?.escapingPlus
            }

            if let cacheStreamURL {
                cacheDownloadTask = Task { [audioStreamCache, downloadService, serverService, cacheSession, weak self] in
                    try? await Task.sleep(for: .seconds(30))
                    guard !Task.isCancelled else { return }
                    if await audioStreamCache.cachedURL(forSongId: songId, serverId: serverId) != nil { return }
                    if await downloadService.isDownloaded(songId: songId, serverId: serverId) { return }
                    let isExpensive = await MainActor.run { serverService.state.isExpensive }
                    if isExpensive && !allowCellular {
                        Logger.player.debug("Cache skipped — cellular for '\(songId, privacy: .public)'")
                        return
                    }
                    do {
                        // TODO(crossfade-followup): cacheSession 30s resource timeout caps large-file caching on slow links
                        try await self?.downloadAndCache(
                            songId: songId,
                            serverId: serverId,
                            streamURL: cacheStreamURL,
                            customHeaders: customHeaders,
                            authRevision: authRevision,
                            using: cacheSession
                        )
                    } catch {
                        Logger.player.debug("Cache download failed for '\(songId, privacy: .public)': \(error.logText, privacy: .public)")
                    }
                }
            } else {
                Logger.player.debug("Cache: no URL for '\(songId, privacy: .public)' in \(cacheFormat.rawValue) — skipping")
            }
        }

        Logger.player.info("[TRANSITION] advancing to '\(song.title, privacy: .public)' (id=\(song.id, privacy: .public)) — starting AudioStreaming")

        stopProgressTimer()
        liveStreamStallTask?.cancel()
        liveStreamStallTask = nil
        let startingPosition = position > 1 ? position : 0
        currentSource = source
        pendingRestoreInfo = startingPosition > 0 ? (seekTime: startingPosition, pause: false) : nil
        // Starting a new track can interrupt a muted parking play (end-of-queue rewind)
        // without going through resume()/stop() — cancel the deferred pause and unmute,
        // otherwise the new track would start silent or get paused 150 ms in.
        restorePauseTask?.cancel()
        restorePauseTask = nil
        if isMutedForRestore {
            audioPlayer.volume = restoredVolume
            isMutedForRestore = false
        }

        #if os(iOS)
        configureAudioSessionIfNeeded()
        #endif

        let fadingInAllowed: Bool
        #if os(iOS)
        fadingInAllowed = shouldFadeIn && !PlayerService.isProblematicRoute(
            portTypes: AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType }
        )
        #else
        fadingInAllowed = shouldFadeIn
        #endif

        if fadingInAllowed {
            audioPlayer.volume = 0
        } else {
            // Reassert the saved volume right before play() — the one reliably-effective moment. Without
            // it, a cold-launched player (default 1.0) plays the first track loud, ignoring a low slider.
            audioPlayer.volume = restoredVolume
        }
        // The awaits above let a newer play() in; it owns the audio now.
        if let request, request != playRequest {
            Logger.player.info("[TRANSITION] start of '\(song.id, privacy: .public)' superseded")
            return
        }
        enqueuePlaybackReport(.starting, track: song, position: startingPosition)
        startEngine(source)
        if fadingInAllowed {
            performFadeIn(duration: crossfadeConfig.duration)
        }

        let duration = song.duration
        await MainActor.run {
            state.currentTrack = song
            state.startedIds.insert(song.id)
            state.duration = duration
            state.position = startingPosition
            state.playbackState = .playing
            state.isPlaybackAvailable = true
        }

        enqueuePlaybackReport(.playing, track: song, position: startingPosition)

        startProgressTimer()

        let artworkURL = await resolveArtworkURL(for: song)
        Logger.player.debug("[TRANSITION] attempting credentials fetch for NowPlaying headers")
        let artworkHeaders: [String: String]
        do {
            artworkHeaders = try await serverService.activeCredentials().customHeaders
        } catch {
            Logger.player.warning("[CREDENTIALS] activeCredentials failed, using empty headers: \(error.logText, privacy: .public)")
            artworkHeaders = [:]
        }
        // Still waiting for sound: the lock screen clock stands until it starts.
        let startRate: Float = await MainActor.run { state.isBuffering } ? 0 : 1
        let snapshot = NowPlayingSnapshot(
            title: song.title,
            artist: song.artist,
            album: song.albumName,
            duration: duration,
            position: startingPosition,
            playbackRate: startRate,
            artworkURL: artworkURL,
            artworkHeaders: artworkHeaders,
            coverArtId: song.coverArtId,
            isLiveStream: false,
            radioStationName: nil,
            songId: song.id
        )
        await nowPlayingService?.update(with: snapshot)
        await saveSession()
        startPositionSaveTimer()
        preloadNextTrackArtwork()
        if let ws = widgetSyncService {
            Task { await ws.onTrackStarted(song) }
        }
        await syncWidget()
    }

    /// Что играет, для виджета «Сейчас играет»: песня или радио.
    private func syncWidget() async {
        guard let ws = widgetSyncService else { return }
        let (isPlaying, track, remaining) = await MainActor.run {
            (state.playbackState == .playing,
             state.currentRadio.map { SharedTrackInfo(station: $0) } ?? state.currentTrack.map { SharedTrackInfo(song: $0) },
             state.isLiveStream || state.duration <= 0 ? nil : max(0, state.duration - state.position))
        }
        widgetSongEnd = isPlaying ? remaining.map { now().addingTimeInterval($0) } : nil
        let endsAt = widgetSongEnd?.addingTimeInterval(Self.widgetEndGrace)
        widgetTask = Task { await ws.onPlayStateChanged(isPlaying: isPlaying, track: track, endsAt: endsAt) }
    }

    /// The song will end at another moment than the widget was told (a repeat, a stall, the real length
    /// read from the stream): without this it would say «не играет» over the music.
    func syncWidgetIfEndMoved() async {
        let remaining = await MainActor.run {
            state.playbackState == .playing && !state.isLiveStream && state.duration > 0 ? state.duration - state.position : nil
        }
        guard let remaining else { return }
        let end = now().addingTimeInterval(remaining)
        if let widgetSongEnd, abs(end.timeIntervalSince(widgetSongEnd)) < Self.widgetEndGrace / 3 { return }
        await syncWidget()
    }

    // MARK: - Live Stream

    func playRadio(_ station: InternetRadioStation) async throws {
        stopWatchingStart()
        cancelPendingScrobble()
        cancelPendingCacheDownload()
        cancelFadeTasks()
        let source = try await mediaResolver.resolveRadio(station)

        let codecResult = await checkCodecSupport(url: source.url, headers: source.customHeaders)
        if case .unsupported(let contentType) = codecResult {
            Logger.player.warning("[RADIO-CODEC] rejected stream, content-type=\(contentType, privacy: .public)")
            await MainActor.run {
                toastService.show(
                    String(localized: "This radio uses an unsupported audio format. Moozig can play MP3 and AAC live streams currently."),
                    style: .error,
                    duration: 5.0
                )
            }
            return
        }

        cancelPendingPrefetch()
        stopProgressTimer()
        liveStreamStallTask?.cancel()
        liveStreamStallTask = nil
        currentSource = source
        pendingRestoreInfo = nil
        // The queue that ended is behind: play after a pause returns to the radio, not to the album.
        stoppedAtEndOfQueue = false
        waveWait = nil
        // Same recovery as startPlayback(): a radio start can interrupt a muted
        // parking play — cancel the deferred pause and unmute before playing.
        restorePauseTask?.cancel()
        restorePauseTask = nil
        if isMutedForRestore {
            audioPlayer.volume = restoredVolume
            isMutedForRestore = false
        }

        #if os(iOS)
        configureAudioSessionIfNeeded()
        #endif

        await MainActor.run {
            state.currentTrack = nil
            state.currentRadio = station
            if state.sleepTimer == .endOfTrack { state.sleepTimer = nil }
            state.isSmartShuffleActive = false
            state.playbackState = .loading
            state.position = 0
            state.duration = 0
        }

        beginAwaitingSound()
        audioPlayer.play(url: source.url, headers: source.customHeaders)

        await MainActor.run {
            state.playbackState = .playing
            state.isPlaybackAvailable = true
        }

        startProgressTimer()
        startLiveStreamStallMonitor(stationName: station.name)

        let artworkHeaders: [String: String]
        do {
            artworkHeaders = try await serverService.activeCredentials().customHeaders
        } catch {
            Logger.player.warning("[CREDENTIALS] activeCredentials failed, using empty headers: \(error.logText, privacy: .public)")
            artworkHeaders = [:]
        }
        let startRate: Float = await MainActor.run { state.isBuffering } ? 0 : 1
        await nowPlayingService?.update(with: NowPlayingSnapshot(
            title: station.name,
            artist: String(localized: "Live Radio"),
            album: nil,
            duration: 0,
            position: 0,
            playbackRate: startRate,
            artworkURL: nil,
            artworkHeaders: artworkHeaders,
            coverArtId: station.coverArt,
            isLiveStream: true,
            radioStationName: station.name,
            songId: nil
        ))

        startPositionSaveTimer()
        await syncWidget()
        Logger.player.info("Started live stream radio '\(station.name, privacy: .public)'")
    }

    // MARK: - Live Stream Codec Check & Failsafe

    private nonisolated enum LiveStreamCodecResult {
        case supported
        case unsupported(contentType: String)
        case ambiguous
    }

    private func checkCodecSupport(url: URL, headers: [String: String]) async -> LiveStreamCodecResult {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringCacheData, timeoutInterval: 2.0)
        request.httpMethod = "HEAD"
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        guard let (_, response) = try? await cacheSession.data(for: request),
              let httpResponse = response as? HTTPURLResponse else {
            Logger.player.debug("[RADIO-CODEC] HEAD request failed or timed out — letting player try")
            return .ambiguous
        }
        let rawType = (httpResponse.allHeaderFields["Content-Type"] as? String ?? "").lowercased()
        let contentType = rawType.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces) ?? ""

        let whitelist: Set<String> = ["audio/mpeg", "audio/mp4", "audio/aac", "audio/x-aac", "audio/aacp"]
        let blacklist: Set<String> = ["audio/flac", "audio/x-flac", "audio/opus", "audio/ogg", "audio/vorbis"]

        if whitelist.contains(contentType) {
            Logger.player.debug("[RADIO-CODEC] content-type=\(contentType, privacy: .public) → supported")
            return .supported
        }
        if blacklist.contains(contentType) {
            return .unsupported(contentType: contentType)
        }
        Logger.player.debug("[RADIO-CODEC] content-type=\(contentType.isEmpty ? "(empty)" : contentType, privacy: .public) → ambiguous, letting player try")
        return .ambiguous
    }

    private func startLiveStreamStallMonitor(stationName: String) {
        liveStreamStallTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            let (isStillLive, position) = await MainActor.run { (self.state.isLiveStream, self.state.position) }
            guard isStillLive, position < 1.0 else { return }
            await self.handleLiveStreamFailure(stationName: stationName, error: nil)
        }
    }

    private func handleLiveStreamFailure(stationName: String, error: Error?) async {
        let isStillLive = await MainActor.run { state.isLiveStream }
        guard isStillLive else { return }

        Logger.player.error("[RADIO-FAILSAFE] live stream '\(stationName, privacy: .public)' failed: \(error?.localizedDescription ?? "stall timeout", privacy: .public)")

        stopProgressTimer()
        audioPlayer.stop()

        await MainActor.run {
            state.currentRadio = nil
            state.playbackState = .idle
            toastService.show(
                String(localized: "Stream unavailable. The radio may be down or use an unsupported format."),
                style: .error,
                duration: 5.0
            )
        }
        await syncWidget()
    }

    // MARK: - Smart Shuffle

    /// Everything needed to put playback back exactly where it was before Smart Shuffle replaced
    /// the queue. `originalQueueOrder` travels with it because `play(tracks:)` clears it on the way in, and a restored queue that had a regular shuffle
    /// applied must still be able to un-shuffle itself afterwards.
    /// `nonisolated` + `Sendable` stated rather than inferred: it is built inside `MainActor.run`
    /// and stored on the actor, so it crosses an isolation boundary, and this module defaults to
    /// MainActor isolation — the same inference that produced errors on Xcode 26.6 and not on 27.
    private nonisolated struct SmartShuffleSnapshot: Sendable {
        let queue: [DisplayableSong]
        let currentIndex: Int
        let currentTrack: DisplayableSong?
        let position: TimeInterval
        let wasPlaying: Bool
        let isShuffled: Bool
        let originalQueueOrder: [DisplayableSong]?
    }

    func playSmartShuffle() async throws {
        let tracks = try await libraryService.smartShuffleQueue(targetSize: 50)
        guard !tracks.isEmpty else {
            Logger.player.info("Smart shuffle returned empty — library too small or no downloads offline")
            throw CassetteError.smartShuffleEmpty
        }

        // Capture what is playing BEFORE play(tracks:) overwrites the queue, so leaving the mode
        // can restore it. A radio is deliberately not captured: playRadio leaves a stale queue
        // behind with no current track, so a snapshot taken over one would restore a phantom
        // queue rather than the station. Leaving the mode from a radio just leaves the mode.
        // `originalQueueOrder` is actor state, so it is read here rather than inside the hop.
        let queueOrderBeforeSmartShuffle = originalQueueOrder
        smartShuffleSnapshot = await MainActor.run {
            guard state.currentRadio == nil, !state.queue.isEmpty else { return nil }
            return SmartShuffleSnapshot(
                queue: state.queue,
                currentIndex: state.currentIndex,
                currentTrack: state.currentTrack,
                position: state.position,
                wasPlaying: state.playbackState == .playing,
                isShuffled: state.isShuffled,
                originalQueueOrder: queueOrderBeforeSmartShuffle
            )
        }

        // play(tracks:) resets isSmartShuffleActive via the new-queue check, so set the flag after.
        try await play(tracks: SameSong.spreadingAdjacent(tracks, song: \.sameSong), startIndex: 0)
        await MainActor.run { state.isSmartShuffleActive = true }

        Logger.player.info("Started Smart Shuffle session with \(tracks.count) tracks (snapshot: \(self.smartShuffleSnapshot != nil, privacy: .public))")
    }

    /// Enters Smart Shuffle, or leaves it and puts the previous queue back.
    ///
    /// One method behind all three entry points so the mode has a single way in and out: before
    /// this, `playSmartShuffle` was one-way and nothing anywhere cleared `isSmartShuffleActive`,
    /// which left the sparkles badge stuck until the user started something else from the library.
    func toggleSmartShuffle() async throws {
        if await MainActor.run(body: { state.isSmartShuffleActive }) {
            await exitSmartShuffle()
        } else {
            try await playSmartShuffle()
        }
    }

    /// Leaves Smart Shuffle, restoring the queue, track and position captured on the way in.
    ///
    /// Restoring re-resolves and restarts the audio, so the exit is audible. That is inherent —
    /// the current track is being replaced — and acceptable for an explicit undo.
    private func exitSmartShuffle() async {
        guard let snapshot = smartShuffleSnapshot else {
            // Entered from a radio or from nothing playing: there is no queue to go back to, so
            // just leave the mode and let whatever is playing carry on.
            await MainActor.run { state.isSmartShuffleActive = false }
            await saveSession()
            Logger.player.info("Left Smart Shuffle — no previous queue to restore")
            return
        }
        smartShuffleSnapshot = nil

        do {
            try await play(tracks: snapshot.queue, startIndex: snapshot.currentIndex)
        } catch {
            Logger.player.error("Leaving Smart Shuffle: restoring the queue failed — \(error.logText, privacy: .public)")
            await MainActor.run { state.isSmartShuffleActive = false }
            return
        }

        // (B) startPlayback consumes and clears pendingRestoreInfo, so the deferred seek can only
        // be armed once play() has returned — before AudioStreaming reports .playing, which is
        // where the seek is applied. If it reported already, that hook has been and gone and the
        // seek has to be issued directly.
        if audioPlayer.state == .playing {
            await seek(to: snapshot.position)
            if !snapshot.wasPlaying { await pause() }
        } else {
            pendingRestoreInfo = (seekTime: snapshot.position, pause: !snapshot.wasPlaying)
        }

        // (A) play(tracks:) treats this as a new queue and clears both; they describe the
        // queue being restored, so they go back afterwards, the way playSmartShuffle sets its own
        // flag after play() rather than before.
        originalQueueOrder = snapshot.originalQueueOrder
        await MainActor.run {
            state.isShuffled = snapshot.isShuffled
            state.isSmartShuffleActive = false
        }
        await saveSession()
        Logger.player.info("Left Smart Shuffle — restored \(snapshot.queue.count, privacy: .public) tracks at index \(snapshot.currentIndex, privacy: .public), pos=\(snapshot.position, format: .fixed(precision: 1))s, wasPlaying=\(snapshot.wasPlaying, privacy: .public)")
    }

    // MARK: - Instant Mix

    /// Starts an Instant Mix. When the caller can supply the seed TRACK (song seeds — every menu that
    /// offers "Instant Mix" on a song already holds it), that track starts immediately and the mix is
    /// built behind it. Album and artist seeds have no track in hand and keep the blocking path.
    ///
    /// This removes the wait rather than shortening it. Measured against a real AudioMuse server, the
    /// blocking path costs 36 s of silence — 12.8 s for the seed query, then 23 s for the fan-out —
    /// and the fan-out calls slow each other down by ~70% while they run.
    func playInstantMix(from seed: InstantMixSeed, startingWith seedTrack: DisplayableSong?) async throws {
        // `??` cannot host an async right-hand side (autoclosures are not concurrency-aware).
        let resolved: DisplayableSong?
        if let seedTrack {
            resolved = seedTrack
        } else {
            resolved = await starterTrack(for: seed)
        }
        guard let starter = resolved else {
            try await buildThenPlayInstantMix(from: seed)
            return
        }
        mixSeedId = starter.id
        do {
            try await play(tracks: [starter], startIndex: 0)
        } catch {
            mixSeedId = nil
            throw error
        }
        // A repeat left on from an album would keep the mix on its first song.
        await setRepeatMode(.off)
        Logger.player.info("[MIX-TIMING] seed '\(starter.id, privacy: .public)' playing immediately — mix building behind it")
        // The seed is already playing, so the audio background mode covers this on its own — the
        // assertion is the safety net for the user who hits pause while the mix is still building.
        mixTask = Task { await BackgroundActivity.run("instant-mix") { await self.appendInstantMix(from: seed, behind: starter) } }
    }

    /// A track to start on when the caller had none. Album and artist mixes are offered from menus and
    /// headers that hold no song, so resolving one here — rather than at each call site — is what makes
    /// the instant start universal instead of song-only.
    ///
    /// Costs one or two catalogue calls, ~100 ms each measured, against a mix build of 30 s and more.
    /// Returning nil falls back to the blocking path, so a failure here is never worse than before.
    private func starterTrack(for seed: InstantMixSeed) async -> DisplayableSong? {
        switch seed {
        case .song:
            // Every song entry point already passes the track it was invoked on, and LibraryService
            // has no single-song fetch to fall back on.
            return nil
        case .album(let id):
            guard let song = (try? await libraryService.album(id: id))?.song?.first else { return nil }
            return DisplayableSong(from: song)
        case .artist(let id):
            guard let albumId = (try? await libraryService.artist(id: id))?.album?.first?.id,
                  let song = (try? await libraryService.album(id: albumId))?.song?.first
            else { return nil }
            return DisplayableSong(from: song)
        }
    }

    /// Builds the mix off the critical path and grafts it behind the already-playing seed.
    private func appendInstantMix(from seed: InstantMixSeed, behind seedTrack: DisplayableSong) async {
        defer { if mixSeedId == seedTrack.id { mixSeedId = nil } }
        do {
            let tracks = try await libraryService.instantMix(from: seed, count: 100)
            // The build takes tens of seconds. If the user moved on in the meantime, appending would
            // graft the mix onto an unrelated queue.
            guard await MainActor.run(body: { state.currentTrack?.id == seedTrack.id }) else {
                Logger.player.info("[INSTANT-MIX] built mix discarded — playback moved on during the build")
                return
            }
            let repeats = SameSong.repeatedIds(in: tracks.map(\.sameSong), after: [seedTrack.sameSong])
            let fresh = tracks.filter { $0.id != seedTrack.id && !repeats.contains($0.id) }
            guard !fresh.isEmpty else {
                // A server with no similarity data (no AudioMuse, no Navidrome agent) answers empty: the
                // seed plays to its end, then the queue ends like any other.
                Logger.player.info("[INSTANT-MIX] no similarity data for seed")
                await MainActor.run {
                    toastService.show(state.waveGoesNext ? "Похожих песен нет, дальше пойдёт волна" : "Похожих песен нет",
                                      style: .info, duration: 4.0)
                }
                return
            }
            await appendToQueue(fresh)
            Logger.player.info("[INSTANT-MIX] appended \(fresh.count, privacy: .public) tracks behind the seed")
        } catch {
            Logger.player.error("[INSTANT-MIX] background build failed: \(error.logText, privacy: .public)")
            await MainActor.run { toastService.showError("Не удалось собрать мгновенный микс.") }
        }
    }

    /// The original blocking path: nothing plays until the whole mix is built. Still used for album and
    /// artist seeds, where there is no track to start from.
    private func buildThenPlayInstantMix(from seed: InstantMixSeed) async throws {
        // End-to-end latency, which is what the user waits through: the whole mix is built before a
        // single note plays. Split into build vs start so the two are attributable separately.
        let tStart = Date()
        let tracks = try await libraryService.instantMix(from: seed, count: 100)
        let buildMs = Int(Date().timeIntervalSince(tStart) * 1000)
        guard !tracks.isEmpty else {
            Logger.player.info("Instant Mix returned empty — no similarity data for seed")
            throw CassetteError.instantMixEmpty
        }
        let tPlay = Date()
        try await play(tracks: tracks, startIndex: 0)
        Logger.player.info("[MIX-TIMING] end-to-end=\(Int(Date().timeIntervalSince(tStart) * 1000), privacy: .public)ms (build=\(buildMs, privacy: .public)ms, start=\(Int(Date().timeIntervalSince(tPlay) * 1000), privacy: .public)ms)")
        await setRepeatMode(.off)
        Logger.player.info("Started Instant Mix with \(tracks.count) tracks")
    }

    func setVolume(_ volume: Float) async {
        let clamped = max(0, min(1, volume))
        audioPlayer.volume = clamped
        // Don't persist 0 — muting should not overwrite the saved restore volume.
        if clamped > 0 {
            UserDefaults.standard.set(clamped, forKey: "cassette.lastVolume")
        }
    }

    func replayGainSettingsDidChange() async {
        let (track, config) = await MainActor.run { (state.currentTrack, replayGainSettings.config) }
        await replayGainService?.apply(currentTrack: track, config: config)
    }

    func crossfadeSettingsDidChange() async {
        crossfadeConfig = await MainActor.run { crossfadeSettings.config }
    }

    // MARK: - Wave after the queue

    func setWaveAfterQueue(_ start: @escaping @MainActor (DisplayableSong) async -> WaveAfterQueue) {
        waveAfterQueue = start
    }

    func setWavePlaying(_ playing: Bool) async { isWavePlaying = playing }

    func setContinuesWithWave(_ enabled: Bool) async {
        await MainActor.run {
            state.continuesWithWave = enabled
            PlayerState.savedContinuesWithWave = enabled
        }
    }

    private var isAwaitingWave: Bool { waveWait == playRequest }

    /// The queue is over: the wave goes on from its last song. False when there is nothing to go on with.
    private func startWaveAfterQueue() async -> Bool {
        if isAwaitingWave { return true }
        guard let waveAfterQueue, !isWavePlaying else { return false }
        if let mixSeedId, await MainActor.run(body: { state.currentTrack?.id }) == mixSeedId { return false }
        let last = await MainActor.run { () -> DisplayableSong? in
            guard state.waveGoesNext, state.repeatMode == .off, !state.isLiveStream,
                  state.queue.indices.contains(state.currentIndex) else { return nil }
            state.playbackState = .loading
            return state.queue[state.currentIndex]
        }
        guard let last else { return false }
        playRequest &+= 1
        let request = playRequest
        waveWait = request
        openWaveAnswer = request
        // The last song may still be starting: the watchdog must neither ask for it again nor pause the wait.
        stopWatchingStart()
        beginAwaitingSound()
        // Nothing sounds until the wave answers: without the assertion iOS suspends the app right here.
        waveAfterQueueTask = Task {
            await BackgroundActivity.run("wave-after-queue") {
                let outcome = await Self.$waveAnswer.withValue(request) { await waveAfterQueue(last) }
                await self.finishWaveWait(request, outcome: outcome)
            }
        }
        return true
    }

    private func finishWaveWait(_ request: Int, outcome: WaveAfterQueue) async {
        if openWaveAnswer == request { openWaveAnswer = nil }
        guard waveWait == request else { return }
        waveWait = nil
        guard outcome != .started else { return }
        // A song added while the wave was asked goes first.
        if await MainActor.run(body: { state.currentIndex + 1 < state.queue.count }) {
            do {
                try await skipToNext()
                return
            } catch {
                await showPlaybackError(error)
            }
        }
        await pauseAtEndOfQueue()
    }

    // MARK: - Pause / Resume

    func pause() async {
        logPlaybackCommand("pause")
        #if os(iOS)
        interruptedWhilePlaying = false
        #endif
        if isAwaitingWave {
            waveWait = nil
            await pauseAtEndOfQueue()
            return
        }
        stopWatchingStart()
        finalizePlaySegment()
        audioPlayer.pause()
        // Only now: these bring the volume back.
        cancelFadeTasks()
        await endSleepFade()
        // A pause while waiting for sound is a pause: the spinner gives way to play.
        _ = await endAwaitingSound()
        // The button flips before the session work: setActive(false) blocks while the output winds down.
        await MainActor.run { state.playbackState = .paused }
        #if os(iOS)
        sessionActivationRetryTask?.cancel()
        sessionActivationRetryTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        await pushPositionSnapshot(rate: 0.0)
        stopProgressTimer()
        stopPositionSaveTimer()
        await saveSession()
        let (pauseTrack, pausePosition) = await MainActor.run { (state.currentTrack, state.position) }
        if let pauseTrack {
            enqueuePlaybackReport(.paused, track: pauseTrack, position: pausePosition)
        }
        await syncWidget()
    }

    func resume() async {
        logPlaybackCommand("resume")
        #if os(iOS)
        interruptedWhilePlaying = false
        #endif
        _ = await dropExpiredSleepTimer()
        // The queue is over and the wave is on its way: there is nothing else to resume.
        guard !isAwaitingWave else { return }
        let restoredPosition = pendingRestoreInfo?.seekTime
        // User explicitly pressed play — cancel any pending restore auto-pause and lift eof guard.
        restorePauseTask?.cancel()
        restorePauseTask = nil
        if isMutedForRestore {
            audioPlayer.volume = restoredVolume
            isMutedForRestore = false
        }
        isRestoringSession = false
        if stoppedAtEndOfQueue, await resumeAfterEndOfQueue() { return }
        stoppedAtEndOfQueue = false
        if await startOverIfEngineIsEmpty() { return }
        // Пароль отвергнут, а на холодном старте играть нечем, кроме адреса со старым паролем: кнопка
        // не переключается на «играет», сессия не забирает звук у других приложений.
        if audioPlayer.state == .ready, AuthGate.shared.isClosed,
           let source = currentSource, await replayableSource(source) == nil { return }
        // The button flips before setActive(true), which blocks.
        await MainActor.run { state.playbackState = .playing }
        #if os(iOS)
        configureAudioSessionIfNeeded()
        #endif
        // Lazily start the accumulator for session-restored tracks that resume for the first time.
        if trackPlayStartDate == nil { trackPlayStartDate = Date() }
        if currentPlaySegmentStart == nil { currentPlaySegmentStart = Date() }

        // Cold-restore path: session activation was deferred at launch, so the player was never
        // started. Start fresh now that the user has explicitly triggered playback.
        if audioPlayer.state == .ready, let source = currentSource {
            if let info = pendingRestoreInfo, info.pause {
                pendingRestoreInfo = (seekTime: info.seekTime, pause: false)
            }
            // Re-resolve through MediaResolver — the stored source was resolved at
            // launch and may be hours old; a stale stream URL fails silently. This
            // mirrors the always-re-resolve invariant every other playback start holds.
            guard let freshSource = await replayableSource(source) else { return }
            currentSource = freshSource
            AudioSessionLog.log("[CMD] resume path=cold-start → play(url:) origin=\(PlaybackCommandOrigin.current.rawValue)")
            startEngine(freshSource)
        } else {
            // AudioStreaming's resume() only acts from its paused state; any other state makes it a silent no-op.
            AudioSessionLog.log("[CMD] resume path=engine-resume engine=\(audioPlayer.state) origin=\(PlaybackCommandOrigin.current.rawValue)")
            audioPlayer.resume()
        }
        await MainActor.run { state.playbackState = .playing }
        await pushPositionSnapshot(rate: 1.0)
        startProgressTimer()
        startPositionSaveTimer()
        await saveSession()
        let (resumeTrack, resumePosition) = await MainActor.run { (state.currentTrack, state.position) }
        if let resumeTrack {
            enqueuePlaybackReport(.playing, track: resumeTrack, position: restoredPosition ?? resumePosition)
        }
        await syncWidget()
    }

    /// Play after the queue ended: what was added behind the last song, or the queue from its start.
    /// Never the last song itself: replaying it would hit EOF at once and stop again.
    /// False when there is nothing to play.
    private func resumeAfterEndOfQueue() async -> Bool {
        let (queue, index, position) = await MainActor.run { (state.queue, state.currentIndex, state.position) }
        guard !queue.isEmpty else { return false }
        pendingRestoreInfo = nil
        let next = index + 1 < queue.count ? index + 1 : 0
        AudioSessionLog.log("[CMD] resume path=end-of-queue → play(tracks:) from track \(next) origin=\(PlaybackCommandOrigin.current.rawValue)")
        do {
            await MainActor.run { state.currentIndex = next }
            try await play(tracks: queue, startIndex: next)
        } catch {
            await rollBackSkip(to: index, position: position, state: .paused, claimed: next)
            await showPlaybackError(error)
        }
        return true
    }

    /// The engine's resume() only acts from its paused state. Stopped, broken, never started or never heard,
    /// it stays silent under a button that says "playing": start the song over from where it stood.
    /// False when the engine can go on by itself.
    private func startOverIfEngineIsEmpty() async -> Bool {
        let now = await MainActor.run { () -> (queue: [DisplayableSong], index: Int, position: TimeInterval, playback: PlaybackState)? in
            guard !state.isLiveStream, state.queue.indices.contains(state.currentIndex) else { return nil }
            return (state.queue, state.currentIndex, state.position, state.playbackState)
        }
        guard let now else { return false }
        let isEmpty: Bool = switch (now.playback, audioPlayer.state) {
        case (.error, _): true
        case (.loading, _): false
        case (_, .stopped), (_, .error), (_, .disposed): true
        case (_, .ready): currentSource == nil
        default: !hasSounded
        }
        guard isEmpty else { return false }
        AudioSessionLog.log("[CMD] resume path=start-over engine=\(audioPlayer.state) → play(tracks:) origin=\(PlaybackCommandOrigin.current.rawValue)")
        do {
            try await play(tracks: now.queue, startIndex: now.index, shuffledFrom: nil,
                           from: pendingRestoreInfo?.seekTime ?? now.position)
        } catch {
            await showPlaybackError(error)
        }
        return true
    }

    private func showPlaybackError(_ error: any Error) async {
        let message = UserFacingError.playbackMessage(error)
        await MainActor.run { toastService.showError(message) }
    }

    /// Fresh download > cache > stream resolution for the cold-start resume path.
    /// Returns nil (caller keeps the stored source) when the track or server is
    /// unknown or resolution fails — local copies resolve without any network.
    private func refreshedColdStartSource() async -> MediaSource? {
        guard let track = await MainActor.run(body: { state.currentTrack }),
              let serverId = await MainActor.run(body: { serverService.state.activeServer?.id }) else { return nil }
        do {
            return try await mediaResolver.resolve(songId: track.id, serverId: serverId)
        } catch {
            Logger.player.warning("[RESTORE] cold-start re-resolve failed — keeping stored source: \(error.logText, privacy: .public)")
            return nil
        }
    }

    /// Источник для повторного запуска той же песни: адрес пересобирается, потому что сохранённый мог быть
    /// собран со старым паролем. nil — пароль отвергнут, а локальной копии нет: старый адрес не шлём.
    private func replayableSource(_ source: MediaSource) async -> MediaSource? {
        if let fresh = await refreshedColdStartSource() { return fresh }
        if AuthGate.shared.isClosed, case .stream = source { return nil }
        return source
    }

    func togglePlayPause() async {
        let isPlaying = await MainActor.run { state.playbackState == .playing }
        if isPlaying || isAwaitingWave { await pause() } else { await resume() }
    }

    /// Diagnostics only (AudioSessionLog): who asked, the engine state now, and again about 500 ms later, which
    /// shows whether AudioStreaming actually followed. When the log is off: one flag read, no string, no task.
    private func logPlaybackCommand(_ command: String) {
        #if os(iOS)
        guard AudioSessionLog.isEnabled else { return }
        let origin = PlaybackCommandOrigin.current.rawValue
        AudioSessionLog.log("[CMD] \(command) origin=\(origin) engine=\(audioPlayer.state) engineRunning=\(audioPlayer.isEngineRunning) interruptionOpen=\(diagnosticInterruptionOpen)")
        Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self else { return }
            AudioSessionLog.log("[CMD] \(command) +500ms origin=\(origin) engine=\(self.audioPlayer.state) engineRunning=\(self.audioPlayer.isEngineRunning) \(AudioSessionLog.activitySummary())")
        }
        #endif
    }

    // MARK: - Stop

    func stop() async {
        stopWatchingStart()
        cancelPendingScrobble()
        cancelPendingCacheDownload()
        cancelPendingPrefetch()
        cancelFadeTasks()
        stopProgressTimer()
        stopPositionSaveTimer()
        restorePauseTask?.cancel()
        restorePauseTask = nil
        if isMutedForRestore {
            audioPlayer.volume = restoredVolume
            isMutedForRestore = false
        }
        liveStreamStallTask?.cancel()
        liveStreamStallTask = nil
        waveWait = nil
        loadingQueueRequest = nil
        songsForLoadingQueue = []
        audioPlayer.stop()
        await setSleepTimer(nil)
        _ = await endAwaitingSound()
        let (stoppedTrack, stoppedPosition) = await MainActor.run { (state.currentTrack, state.position) }
        if let stoppedTrack {
            enqueuePlaybackReport(.stopped, track: stoppedTrack, position: stoppedPosition)
        }
        #if os(iOS)
        sessionActivationRetryTask?.cancel()
        sessionActivationRetryTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        accumulatedPlayedSeconds = 0
        currentPlaySegmentStart = nil
        trackPlayStartDate = nil
        await replayGainService?.resetGain()
        currentSource = nil
        pendingRestoreInfo = nil
        isRestoringSession = false
        await MainActor.run {
            state.playbackState = .idle
            state.currentTrack = nil
            state.currentRadio = nil
            state.isSmartShuffleActive = false
            state.queue = []
            state.position = 0
            state.duration = 0
        }
        await syncWidget()
    }

    // MARK: - Sleep timer

    func setSleepTimer(_ timer: SleepTimer?) async {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        if isSleepFading {
            isSleepFading = false
            audioPlayer.volume = restoredVolume
        }
        switch timer {
        case .at(let date): sleepTimerTask = Task { [weak self] in await self?.runSleepTimer(until: date) }
        // The song may already be fading into the next one: it plays to its end after all.
        case .endOfTrack: cancelFadeTasks()
        case nil: break
        }
        await MainActor.run { state.sleepTimer = timer }
    }

    private func runSleepTimer(until date: Date) async {
        while now() < date {
            do { try await sleep(.seconds(date.timeIntervalSince(now()))) } catch { return }
        }
        let playback = await MainActor.run { state.playbackState }
        guard !Task.isCancelled else { return }
        if playback == .playing || playback == .loading {
            // Takes the volume over from a crossfade.
            fadeOutTask?.cancel(); fadeOutTask = nil
            fadeInTask?.cancel(); fadeInTask = nil
            isFadingOut = false
            isSleepFading = true
            let volume = audioPlayer.volume, steps = 200
            for step in 1...steps {
                audioPlayer.volume = Self.crossfadeVolume(base: volume, progress: Double(step) / Double(steps), phase: .fadeOut)
                try? await sleep(sleepFadeDuration / steps)
                guard !Task.isCancelled, isSleepFading else { return }
            }
            await pause()
        } else {
            #if os(iOS)
            // Silent because of a call: the music must not come back after it.
            interruptedWhilePlaying = false
            #endif
            await MainActor.run { state.sleepTimer = nil }
        }
    }

    /// The music has stopped inside the fade: the volume comes back and the timer is done.
    private func endSleepFade() async {
        guard isSleepFading else { return }
        isSleepFading = false
        audioPlayer.volume = restoredVolume
        await MainActor.run { state.sleepTimer = nil }
    }

    /// The date passed while the app was suspended: play now means play. True when there was such a timer.
    private func dropExpiredSleepTimer() async -> Bool {
        guard !isSleepFading, case .at(let date) = await MainActor.run(body: { state.sleepTimer }), date <= now() else { return false }
        await setSleepTimer(nil)
        return true
    }

    // MARK: - Seek

    func seek(to position: TimeInterval) async {
        // Reject malformed targets (NaN/inf). A scrubber drag against a zero-width track produces NaN, which
        // would trap in the AudioStreaming engine's Int64(time / duration). The single chokepoint for every
        // seek caller (UI, lyrics, lock screen). A malformed seek is a silent no-op — NOT a jump to zero.
        guard position.isFinite else {
            Logger.player.warning("seek ignored — non-finite target")
            return
        }
        guard await MainActor.run(body: { !state.isLiveStream }) else {
            Logger.player.debug("seek ignored — live stream mode")
            return
        }
        // Cancel any active fade and restore volume — repositioning during a fade
        // would otherwise leave the player stuck at a low volume.
        cancelFadeTasks()
        // Finalize the current segment and start a fresh one so that only
        // audio actually heard after the seek point is counted in played time.
        if currentPlaySegmentStart != nil {
            finalizePlaySegment()
            currentPlaySegmentStart = Date()
        }
        // Nothing is loaded after the end of the queue: play goes on from here, not from the first song.
        stoppedAtEndOfQueue = false
        if let info = pendingRestoreInfo {
            // The song has not started yet: the engine has nothing to seek in, the start will.
            pendingRestoreInfo = (seekTime: position, pause: info.pause)
        } else {
            audioPlayer.seek(to: position)
        }
        await MainActor.run { state.position = position }
        await pushPositionSnapshot()
        await saveSession()
        await syncWidget()
    }

    // MARK: - Skip

    /// Where a skip lands. Pure, so the rules are testable without an audio engine.
    enum SkipStep: Equatable {
        case play(Int)
        case restart
        case endOfQueue
    }

    nonisolated static func nextStep(index: Int, count: Int, repeatAll: Bool) -> SkipStep {
        if index + 1 < count { return .play(index + 1) }
        return repeatAll && count > 0 ? .play(0) : .endOfQueue
    }

    /// < 3 s into the track: go back; at track 0 or after 3 s: restart current.
    /// `alwaysTrack` (a swipe) goes back whatever the position; only track 0 restarts.
    nonisolated static func previousStep(index: Int, position: TimeInterval, alwaysTrack: Bool = false) -> SkipStep {
        (position >= 3 && !alwaysTrack) || index == 0 ? .restart : .play(index - 1)
    }

    func skipToNext() async throws {
        // Read and claim the target index in one MainActor hop: a second tap arriving while this one
        // is still resolving then steps on from the claimed index instead of replaying the same one.
        let claim = await MainActor.run { () -> (queue: [DisplayableSong], step: SkipStep, from: Int, position: TimeInterval, was: PlaybackState)? in
            guard !state.isLiveStream else { return nil }
            let from = state.currentIndex, position = state.position, was = state.playbackState
            let step = Self.nextStep(index: state.currentIndex, count: state.queue.count,
                                     repeatAll: state.repeatMode == .all)
            if case .play(let index) = step {
                state.currentIndex = index
                state.position = 0
            }
            return (state.queue, step, from, position, was)
        }
        guard let claim else {
            Logger.player.debug("skipToNext ignored — live stream mode")
            return
        }
        switch claim.step {
        case .play(let index):
            let next = claim.queue[index]
            Logger.player.info("[TRANSITION] skipToNext → index=\(index) id=\(next.id, privacy: .public) title=\(next.title, privacy: .public)")
            do {
                try await play(tracks: claim.queue, startIndex: index)
            } catch {
                await rollBackSkip(to: claim.from, position: claim.position, state: claim.was, claimed: index)
                throw error
            }
        case .restart, .endOfQueue:
            if await startWaveAfterQueue() { return }
            await pauseAtEndOfQueue()
        }
    }

    func skipToPrevious() async throws { try await skipBack(alwaysTrack: false) }

    func skipToPreviousTrack() async throws { try await skipBack(alwaysTrack: true) }

    private func skipBack(alwaysTrack: Bool) async throws {
        // Claimed like skipToNext; the position resets with the index so a quick second tap goes back
        // one more track instead of reading the old track's position and restarting.
        let claim = await MainActor.run { () -> (queue: [DisplayableSong], step: SkipStep, from: Int, position: TimeInterval, was: PlaybackState)? in
            guard !state.isLiveStream else { return nil }
            let from = state.currentIndex, position = state.position, was = state.playbackState
            let step = Self.previousStep(index: state.currentIndex, position: state.position, alwaysTrack: alwaysTrack)
            if case .play(let index) = step {
                state.currentIndex = index
                state.position = 0
            }
            return (state.queue, step, from, position, was)
        }
        guard let claim else {
            Logger.player.debug("skipToPrevious ignored — live stream mode")
            return
        }
        if case .play(let index) = claim.step {
            do {
                try await play(tracks: claim.queue, startIndex: index)
            } catch {
                await rollBackSkip(to: claim.from, position: claim.position, state: claim.was, claimed: index)
                throw error
            }
        } else {
            await seek(to: 0)
        }
    }

    /// A skip that could not start (offline, server gone) leaves the song that still plays on screen,
    /// unless a newer tap has already moved on from the claimed index.
    private func rollBackSkip(to index: Int, position: TimeInterval, state previous: PlaybackState, claimed: Int) async {
        await MainActor.run {
            guard state.currentIndex == claimed else { return }
            state.currentIndex = index
            state.position = position
            state.playbackState = previous
        }
    }

    // MARK: - Queue management

    func setRepeatMode(_ mode: RepeatMode) async {
        guard await MainActor.run(body: { !state.isLiveStream }) else {
            Logger.player.debug("setRepeatMode ignored — live stream mode")
            return
        }
        await MainActor.run { state.repeatMode = mode }
        await saveSession()
    }

    func toggleShuffle() async {
        guard await MainActor.run(body: { !state.isLiveStream }) else {
            Logger.player.debug("toggleShuffle ignored — live stream mode")
            return
        }
        let isCurrentlyShuffled = await MainActor.run { state.isShuffled }
        if isCurrentlyShuffled {
            await restoreOriginalQueueOrder()
            await MainActor.run { state.isShuffled = false }
        } else {
            await shuffleUpNext()
            await MainActor.run { state.isShuffled = true }
        }
        await saveSession()
    }

    private func shuffleUpNext() async {
        let (queue, currentIndex) = await MainActor.run { (state.queue, state.currentIndex) }
        originalQueueOrder = queue
        guard currentIndex + 1 < queue.count else { return }
        let head = Array(queue[...currentIndex])
        // The same recording under two ids (library duplicates) must not land back to back, current included.
        let shuffled = SameSong.spreadingAdjacent([queue[currentIndex]] + queue[(currentIndex + 1)...].shuffled(), song: \.sameSong).dropFirst()
        await MainActor.run { state.queue = head + shuffled }
    }

    private func restoreOriginalQueueOrder() async {
        guard let original = originalQueueOrder,
              let currentTrack = await MainActor.run(body: { state.currentTrack }),
              let restoredIndex = original.firstIndex(where: { $0.id == currentTrack.id })
        else { return }
        await MainActor.run {
            state.queue = original
            state.currentIndex = restoredIndex
        }
        originalQueueOrder = nil
    }

    func appendToQueue(_ tracks: [DisplayableSong]) async {
        guard await MainActor.run(body: { !state.isLiveStream }) else {
            Logger.player.debug("appendToQueue ignored — live stream mode")
            return
        }
        originalQueueOrder?.append(contentsOf: tracks)
        await MainActor.run { state.queue.append(contentsOf: tracks) }
        await saveSession()
    }

    func playNext(_ songs: [DisplayableSong]) async {
        // Empty-queue Play Next starts playback immediately, which is its own visible feedback — no
        // confirmation toast there, matching Play. Radio ignores it altogether.
        let joinsQueue = await MainActor.run { !state.isLiveStream && !state.queue.isEmpty }
        await insertNext(songs)
        guard joinsQueue, !songs.isEmpty else { return }
        await presentQueueConfirmation(
            waveQueueConfirmation(songs.count) ?? String(localized: "\(songs.count) songs playing next"),
            coverArtId: songs.first?.coverArtId
        )
    }

    func insertNext(_ songs: [DisplayableSong]) async {
        guard await MainActor.run(body: { !state.isLiveStream }) else {
            Logger.player.debug("insertNext ignored — live stream mode")
            return
        }
        // The queue on screen is about to be replaced: the songs belong to the one that wins.
        if let loadingQueueRequest, loadingQueueRequest == playRequest {
            songsForLoadingQueue.insert(contentsOf: songs, at: 0)
            return
        }
        let (queue, currentIndex) = await MainActor.run { (state.queue, state.currentIndex) }
        if queue.isEmpty {
            do {
                try await play(tracks: songs, startIndex: 0)
            } catch {
                Logger.player.error("[PLAYBACK] playNext: play() failed on empty queue: \(error.logText, privacy: .public)")
            }
        } else {
            let insertAt = min(currentIndex + 1, queue.count)
            if let original = originalQueueOrder {
                // After the current song in the unshuffled order too, or turning shuffle off would drop them.
                let current = original.firstIndex { $0.id == queue[currentIndex].id } ?? original.count - 1
                originalQueueOrder?.insert(contentsOf: songs, at: current + 1)
            }
            await MainActor.run { state.queue.insert(contentsOf: songs, at: insertAt) }
            Logger.player.info("Inserted \(songs.count) song(s) at queue position \(insertAt)")
            await saveSession()
        }
    }

    func playNext(_ song: DisplayableSong) async {
        await playNext([song])
    }

    func addToQueue(_ songs: [DisplayableSong]) async {
        await appendToQueue(songs)
        // appendToQueue is also the silent leaf the Instant Mix and the wave use, so the confirmation
        // lives here on the user-facing path. Re-check live stream: appendToQueue no-ops on radio.
        guard !songs.isEmpty,
              await MainActor.run(body: { !state.isLiveStream }) else { return }
        await presentQueueConfirmation(
            waveQueueConfirmation(songs.count) ?? String(localized: "\(songs.count) songs added to queue"),
            coverArtId: songs.first?.coverArtId
        )
    }

    /// While the Wave plays, the user's songs go right after the current one (WaveModel keeps them
    /// there) and the Wave resumes after them — both Play Next and Add to Queue say so.
    private func waveQueueConfirmation(_ count: Int) -> String? {
        guard isWavePlaying else { return nil }
        return count == 1
            ? String(localized: "Playing next, then back to the Wave")
            : String(localized: "\(count) songs playing next, then back to the Wave")
    }

    func addToQueue(_ song: DisplayableSong) async {
        await addToQueue([song])
    }

    /// Presents an enqueue confirmation toast on the main actor. Callers guard against empty
    /// batches (failed lazy loads) and live-stream mode so those no-op paths stay silent.
    private func presentQueueConfirmation(_ message: String, coverArtId: String? = nil) async {
        await MainActor.run { toastService.showConfirmation(message, coverArtId: coverArtId) }
    }

    func removeFromQueue(at index: Int) async {
        guard await MainActor.run(body: { !state.isLiveStream }) else {
            Logger.player.debug("removeFromQueue ignored — live stream mode")
            return
        }
        let (queueCount, currentIndex) = await MainActor.run { (state.queue.count, state.currentIndex) }
        guard index >= 0, index < queueCount else { return }
        guard index != currentIndex else {
            Logger.player.warning("removeFromQueue: index \(index) is current track — ignored")
            return
        }
        let removed = await MainActor.run {
            if index < state.currentIndex { state.currentIndex -= 1 }
            return state.queue.remove(at: index)
        }
        if let place = originalQueueOrder?.lastIndex(where: { $0.id == removed.id }) {
            originalQueueOrder?.remove(at: place)
        }
        let newIdx = await MainActor.run { state.currentIndex }
        Logger.player.info("Removed track at \(index), currentIndex now \(newIdx)")
        await saveSession()
    }

    func moveInQueue(fromIndex: Int, toIndex: Int) async {
        guard await MainActor.run(body: { !state.isLiveStream }) else {
            Logger.player.debug("moveInQueue ignored — live stream mode")
            return
        }
        let (queueCount, currentIndex) = await MainActor.run { (state.queue.count, state.currentIndex) }
        guard fromIndex >= 0, fromIndex < queueCount else { return }
        guard toIndex >= 0, toIndex <= queueCount else { return }
        guard fromIndex != toIndex else { return }
        await MainActor.run {
            // Replicates Array.move(fromOffsets:toOffset:) semantics without SwiftUI:
            // element ends up at toIndex-1 when fromIndex < toIndex, or toIndex otherwise.
            let song = state.queue.remove(at: fromIndex)
            let dest = fromIndex < toIndex ? toIndex - 1 : toIndex
            state.queue.insert(song, at: dest)
            if fromIndex == currentIndex {
                state.currentIndex = fromIndex < toIndex ? toIndex - 1 : toIndex
            } else if fromIndex < currentIndex && toIndex > currentIndex {
                state.currentIndex -= 1
            } else if fromIndex > currentIndex && toIndex <= currentIndex {
                state.currentIndex += 1
            }
        }
        let newIdx = await MainActor.run { state.currentIndex }
        Logger.player.info("Moved track \(fromIndex)→\(toIndex), currentIndex now \(newIdx)")
        await saveSession()
    }

    // MARK: - Session persistence

    private func continuePlayback(
        queue: [DisplayableSong],
        currentIndex: Int,
        position: TimeInterval,
        shouldResume: Bool,
        repeatMode: RepeatMode
    ) async throws {
        guard queue.indices.contains(currentIndex) else { return }
        // Re-checked here, next to the mutation it guards: between the caller's check and this
        // actor running, the user can press play — and then we would stop what they just started.
        let isPaused = await MainActor.run { state.playbackState == .paused }
        guard isPaused else {
            Logger.player.debug("Playback continuation skipped: playback started locally")
            return
        }

        // Tear down any local playback before replacing its queue. `stop()` also cancels pending
        // restore/crossfade work, which prevents an old delegate callback from racing continuation.
        await stop()
        stoppedAtEndOfQueue = false

        let track = queue[currentIndex]
        let safePosition: TimeInterval
        if position.isFinite {
            safePosition = track.duration > 0
                ? min(max(0, position), max(0, track.duration - 0.25))
                : max(0, position)
        } else {
            safePosition = 0
        }

        await MainActor.run {
            state.queue = queue
            state.startedIds = Set(queue[...currentIndex].map(\.id))
            state.currentIndex = currentIndex
            state.currentTrack = track
            state.currentRadio = nil
            state.position = safePosition
            state.duration = track.duration
            state.repeatMode = repeatMode
            state.playbackState = .paused
        }

        await prepareCurrentTrackForRestoration(track: track, position: safePosition)
        let isAvailable = await MainActor.run { state.isPlaybackAvailable }
        guard isAvailable else {
            throw CassetteError.offlineUnavailable(songId: track.id)
        }

        await saveSession()
        if shouldResume {
            await resume()
        }
        Logger.player.info("Playback continued from another device: \(queue.count, privacy: .public) tracks, index \(currentIndex, privacy: .public), pos=\(safePosition, format: .fixed(precision: 1), privacy: .public)s")
    }

    /// Lightweight position-only flush — called from scenePhase .inactive on iOS
    /// to protect the current position against a fast process kill.
    func saveCurrentPosition() async {
        let pos = audioPlayer.progress
        guard pos > 0 else { return }
        await sessionService.savePosition(pos)
        Task { [weak self] in await self?.saveServerPlayQueueIfNeeded(force: true) }
    }

    private func saveSession() async {
        let snapshot = await MainActor.run {
            SessionPayload(
                currentIndex: state.currentIndex,
                currentPosition: state.position,
                queue: state.queue,
                currentTrack: state.currentTrack,
                repeatMode: state.repeatMode
            )
        }
        await sessionService.save(playerState: snapshot)
        // Throttled: saveSession() is called from a dozen places, and every upload sends the
        // whole list of queue ids. Only the backgrounding flush below skips the throttle.
        Task { [weak self] in await self?.saveServerPlayQueueIfNeeded(force: false) }
    }

    /// Adopts the queue saved by another Cassette installation on the same server account.
    ///
    /// Runs off the cold-start path (see `AppLaunchSteps.live`), so a slow server delays nothing
    /// the user is waiting for. Returns `true` only when a remote queue was actually adopted.
    func restoreFromOtherDevice() async -> Bool {
        guard PlaybackContinuationPreference.isEnabled(), !isCheckingRemoteContinuation else {
            return false
        }
        isCheckingRemoteContinuation = true
        defer { isCheckingRemoteContinuation = false }
        do {
            guard let remote = try await libraryService.getPlayQueue() else { return false }
            let local = await MainActor.run {
                (ids: state.queue.map(\.id), currentId: state.currentTrack?.id, repeatMode: state.repeatMode)
            }
            guard let plan = PlaybackContinuationPlan.make(
                from: remote,
                localQueueIds: local.ids,
                localCurrentId: local.currentId
            ) else { return false }

            // Same queue as ours keeps its repeat mode; a queue from elsewhere starts clean.
            let repeatMode: RepeatMode = local.ids == plan.songIds ? local.repeatMode : .off
            try await continuePlayback(
                queue: plan.songs,
                currentIndex: plan.currentIndex,
                position: plan.position,
                shouldResume: false,
                repeatMode: repeatMode
            )
            return true
        } catch {
            Logger.player.debug("Playback continuation unavailable; keeping local session: \(error.logText, privacy: .public)")
            return false
        }
    }

    private func saveServerPlayQueueIfNeeded(force: Bool) async {
        guard PlaybackContinuationPreference.isEnabled() else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastServerQueueSaveAt) >= 5 else { return }

        let snapshot = await MainActor.run {
            (state.queue.map(\.id), state.currentIndex, state.position, state.currentTrack != nil)
        }
        guard snapshot.3, !snapshot.0.isEmpty else { return }
        lastServerQueueSaveAt = now
        do {
            try await libraryService.savePlayQueue(
                songIds: snapshot.0,
                currentIndex: snapshot.1,
                positionSeconds: snapshot.2
            )
        } catch {
            Logger.player.debug("Server play-queue save skipped: \(error.logText, privacy: .public)")
        }
    }

    func restoreSession() async {
        guard let data = await sessionService.loadRestoredSession() else { return }

        let track = data.queue[data.currentIndex]
        await MainActor.run {
            state.queue = data.queue
            state.startedIds = Set(data.queue[...data.currentIndex].map(\.id))
            state.currentIndex = data.currentIndex
            state.currentTrack = track
            state.currentRadio = nil
            state.position = data.currentPosition
            state.duration = data.currentTrackDuration
            state.repeatMode = data.repeatMode
            state.playbackState = .paused
        }

        // If the saved session was parked at the END of a track (the queue had finished, or the next song could
        // not start), mark it so resume() moves on instead of replaying the track's tail and immediately
        // hitting EOF — a phantom transition at cold start. pauseAtEndOfQueue parks position exactly at duration,
        // and a mid-track pause leaves position < duration, so the tight epsilon distinguishes the two.
        if data.repeatMode == .off,
           data.currentTrackDuration > 0,
           data.currentPosition >= data.currentTrackDuration - 0.1 {
            stoppedAtEndOfQueue = true
            Logger.player.info("[RESTORE] session was parked at the end of a track — resume will move on")
        }

        await prepareCurrentTrackForRestoration(track: track, position: data.currentPosition)
        Logger.player.info("Session restored: \(data.queue.count) tracks, index \(data.currentIndex), pos=\(data.currentPosition, format: .fixed(precision: 1))s")
    }

    private func prepareCurrentTrackForRestoration(track: DisplayableSong, position: TimeInterval) async {
        // Set the guard immediately — before any await — so handleNetworkRestored() cannot
        // race in during mediaResolver.resolve() and trigger a second play() call that would
        // consume pendingRestoreInfo before the deferred seek is applied.
        isRestoringSession = true

        guard let serverId = await MainActor.run(body: { serverService.state.activeServer?.id }) else {
            Logger.player.warning("Session restore: no active server, skipping player prep")
            isRestoringSession = false
            return
        }

        let source: MediaSource
        do {
            source = try await mediaResolver.resolve(songId: track.id, serverId: serverId)
        } catch {
            Logger.player.error("Session restore: failed to resolve media — \(error)")
            await MainActor.run { state.isPlaybackAvailable = false }
            isRestoringSession = false
            return
        }

        stopProgressTimer()
        currentSource = source
        // Seek to saved position on first play; pause flag cleared in resume() when user
        // explicitly starts playback, or kept if user hasn't tapped play yet.
        pendingRestoreInfo = (seekTime: position, pause: true)

        // Apply ReplayGain after restore state is fully committed (no suspension between
        // currentSource and pendingRestoreInfo above). globalGain is set on the EQ node
        // and takes effect when audio flows, so applying while paused is correct.
        let config = await MainActor.run { replayGainSettings.config }
        await replayGainService?.apply(track: track, config: config)
        Logger.player.debug("[RESTORE] ReplayGain applied for '\(track.title, privacy: .public)'")

        // Session activation is intentionally deferred to the first user-triggered play.
        // Activating here would grab the audio route from other devices (e.g. Mac+AirPods)
        // before the user has indicated intent to listen.

        await MainActor.run { state.isPlaybackAvailable = true }
        Logger.player.info("Session restore: '\(track.title)' queued at \(position, format: .fixed(precision: 1))s (playback deferred)")

        // Populate MPNowPlayingInfoCenter in paused state so lock screen controls appear
        // immediately when the user resumes — resume() only sends a position-only update
        // which would start from an empty dict otherwise.
        let duration = await MainActor.run { state.duration }
        let artworkURL = await resolveArtworkURL(for: track)
        let artworkHeaders: [String: String]
        do {
            artworkHeaders = try await serverService.activeCredentials().customHeaders
        } catch {
            Logger.player.warning("[CREDENTIALS] activeCredentials failed, using empty headers: \(error.logText, privacy: .public)")
            artworkHeaders = [:]
        }
        await nowPlayingService?.update(with: NowPlayingSnapshot(
            title: track.title,
            artist: track.artist,
            album: track.albumName,
            duration: duration,
            position: position,
            playbackRate: 0.0,
            artworkURL: artworkURL,
            artworkHeaders: artworkHeaders,
            coverArtId: track.coverArtId,
            isLiveStream: false,
            radioStationName: nil,
            songId: track.id
        ))
        isRestoringSession = false
    }

    func handleNetworkRestored() async {
        // Don't race with an in-progress session restore; prepareCurrentTrackForRestoration
        // sets isRestoringSession before its first await so this check is reliable.
        guard !isRestoringSession else {
            Logger.player.info("Network restored — session restore already in progress, skipping re-prepare")
            return
        }
        if startWatchdogTask != nil, await MainActor.run(body: { state.isBuffering }) {
            Logger.player.info("Network restored — starting the silent song again")
            await retryStart()
            return
        }
        let (isAvailable, track, position) = await MainActor.run {
            (state.isPlaybackAvailable, state.currentTrack, state.position)
        }
        guard !isAvailable, let track else { return }
        Logger.player.info("Network restored — re-preparing '\(track.title)'")
        await prepareCurrentTrackForRestoration(track: track, position: position)
    }

    // MARK: - Position save timer

    private func startPositionSaveTimer() {
        stopPositionSaveTimer()
        positionSaveTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                guard !isRestoringSession else { continue }
                // Position-only update — queue/track/mode already saved at each state change. Check the
                // actor-local seekability first (no MainActor hop): a non-seekable stream can't restore a
                // position, so skip the hop entirely rather than reading state only to discard it.
                guard audioPlayer.isSeekable else { continue }
                let (isPlaying, pos) = await MainActor.run {
                    (state.playbackState == .playing, state.position)
                }
                guard isPlaying else { continue }
                await sessionService.savePosition(pos)
                await saveServerPlayQueueIfNeeded(force: false)
            }
        }
    }

    private func stopPositionSaveTimer() {
        positionSaveTask?.cancel()
        positionSaveTask = nil
    }

    // MARK: - Progress timer

    private func startProgressTimer() {
        stopProgressTimer()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { break }
                // Not at its place yet: the engine still says 0:00.
                guard await self.pendingRestoreInfo == nil else { continue }
                let progress = self.audioPlayer.progress
                let audioDuration = self.audioPlayer.duration
                await MainActor.run {
                    let cur = self.state.duration
                    let clamped = cur > 0 ? min(progress, cur) : progress
                    self.state.position = clamped
                    // Refine duration when AudioStreaming parses the real value from the stream.
                    if audioDuration > 0, abs(audioDuration - cur) > 0.5 {
                        self.state.duration = audioDuration
                    }
                }
                await self.periodicNowPlayingPush(elapsed: progress)
                await self.checkScrobbleThreshold()
                await self.checkPrefetchThreshold()
                await self.checkFadeOutThreshold()
                await self.syncWidgetIfEndMoved()
            }
        }
    }

    private func stopProgressTimer() {
        progressTask?.cancel()
        progressTask = nil
    }

    // MARK: - Scrobble

    /// Cancels any pending playing-now task. Called when switching tracks,
    /// switching to radio, or stopping. Safe to call when no task is scheduled.
    private func cancelPendingScrobble() {
        playingNowTask?.cancel()
        playingNowTask = nil
    }

    private func checkScrobbleThreshold() async {
        guard let song = await MainActor.run(body: { state.currentTrack }) else { return }
        fireScrobbleIfThresholdMet(song: song)
    }

    // Synchronous split required by Swift 6: mutating a struct property (`detector`)
    // is only legal in a non-async actor method (no suspension points → no reentrancy window).
    private func fireScrobbleIfThresholdMet(song: DisplayableSong) {
        let duration = song.duration
        let songId = song.id
        let segmentContrib = currentPlaySegmentStart.map { Date().timeIntervalSince($0) } ?? 0
        let accumulated = accumulatedPlayedSeconds + segmentContrib
        guard detector.check(duration: duration, accumulated: accumulated) else { return }
        let startDate = trackPlayStartDate ?? Date()
        Task { [libraryService] in
            await libraryService.scrobble(songId: songId, submission: true)
        }
        Task { [listenBrainzService] in
            await listenBrainzService.notifyScrobbleThreshold(song: song, startDate: startDate)
        }
    }

    private func cancelPendingCacheDownload() {
        cacheDownloadTask?.cancel()
        cacheDownloadTask = nil
    }

    // MARK: - Next-track prefetch

    private func cancelPendingPrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchingSongId = nil
        prefetchQueue = []
        prefetchPlan = []
    }

    /// How many songs ahead are kept in cache: enough for a few tunnels in a row.
    nonisolated static let prefetchDepth = 3

    /// Another song starts: its own plan comes later, but a download it still needs goes on.
    private func dropStalePrefetch() async {
        let ahead = await MainActor.run { Set(songsAhead.map(\.id)) }
        prefetchPlan = []
        prefetchQueue.removeAll { !ahead.contains($0.id) }
        if let prefetchingSongId, !ahead.contains(prefetchingSongId) { cancelPendingPrefetch() }
    }

    @MainActor private var songsAhead: [DisplayableSong] {
        let depth = Self.prefetchDepth(cacheLimit: cacheSettings.maxTracks)
        return Array(state.queue.dropFirst(state.currentIndex + 1).prefix(depth))
    }

    /// The cache also holds the playing song and drops the oldest file first: a deeper reserve
    /// would push out the very song that comes next.
    nonisolated static func prefetchDepth(cacheLimit: Int) -> Int {
        max(1, min(prefetchDepth, cacheLimit - 1))
    }

    nonisolated static func shouldSchedulePrefetch(crossfadeDuration: Double, remaining: Double) -> Bool {
        guard crossfadeDuration > 0 else { return false }
        return remaining <= crossfadeDuration + 15.0
    }

    /// What the progress tick does about the prefetch of the next songs.
    enum PrefetchStep: Equatable, Sendable {
        case wait
        /// Nothing is next any more: drop the in-flight download.
        case cancel
        case start
    }

    /// Playback seconds before the next track is prefetched, so «Дальше» plays from cache.
    /// Not at 0: flicking through tracks would download each next one for nothing.
    nonisolated static let earlyPrefetchDelay: Double = 5

    /// `next`: the nearest songs of the queue; `planned`: those already taken care of (empty after a track change).
    /// `isSwitchingTrack`: the queue index already points at a new track that has not started yet
    /// (position still belongs to the old one); that start resets the plan anyway.
    nonisolated static func prefetchStep(position: Double, remaining: Double, crossfadeDuration: Double,
                                         next: [String], planned: [String],
                                         isSwitchingTrack: Bool = false) -> PrefetchStep {
        if isSwitchingTrack || next == planned { return .wait }
        if next.isEmpty { return .cancel }
        // Queue changed under a planned prefetch (the wave reshuffled what comes next): switch right away.
        if !planned.isEmpty { return .start }
        let due = position >= earlyPrefetchDelay
            || shouldSchedulePrefetch(crossfadeDuration: crossfadeDuration, remaining: remaining)
        return due ? .start : .wait
    }

    nonisolated static func shouldProceedWithPrefetch(isExpensive: Bool, allowCellular: Bool) -> Bool {
        if isExpensive && !allowCellular { return false }
        return true
    }

    private func canPrefetch() async -> Bool {
        let (isExpensive, allowCellular) = await MainActor.run {
            (serverService.state.isExpensive, cacheSettings.cacheOverCellular)
        }
        return PlayerService.shouldProceedWithPrefetch(isExpensive: isExpensive, allowCellular: allowCellular)
    }

    // internal: called from tests instead of waiting for the tick
    func checkPrefetchThreshold() async {
        let (duration, position, ahead, serverId, switching) = await MainActor.run {
            // skip moves the index before the new track starts and resets position.
            let switching = !state.queue.indices.contains(state.currentIndex)
                || state.queue[state.currentIndex].id != state.currentTrack?.id
            return (state.duration, state.position, songsAhead, serverService.state.activeServer?.id, switching)
        }
        guard duration > 0, let serverId else { return }
        switch PlayerService.prefetchStep(position: position, remaining: duration - position,
                                          crossfadeDuration: crossfadeConfig.duration,
                                          next: ahead.map(\.id), planned: prefetchPlan,
                                          isSwitchingTrack: switching) {
        case .wait:
            return
        case .cancel:
            cancelPendingPrefetch()
        case .start:
            Logger.player.info("[PREFETCH] planning \(ahead.count) song(s) (position=\(String(format: "%.1f", position))s)")
            // Not planned on a refused network: the reserve starts once Wi-Fi is back, not at the next song.
            guard await canPrefetch() else { return }
            let isInFlightNeeded = prefetchingSongId.map { id in ahead.contains { $0.id == id } } ?? false
            if !isInFlightNeeded { cancelPendingPrefetch() }
            prefetchPlan = ahead.map(\.id)
            prefetchQueue = ahead.filter { $0.id != prefetchingSongId }
            guard !isInFlightNeeded else { return }
            prefetchTask = Task { [weak self] in await self?.runPrefetch(serverId: serverId) }
        }
    }

    /// One song at a time: the nearest one gets the whole network.
    private func runPrefetch(serverId: UUID) async {
        while !Task.isCancelled, !prefetchQueue.isEmpty {
            let songId = prefetchQueue.removeFirst().id
            prefetchingSongId = songId
            await prefetch(songId: songId, serverId: serverId)
            // Whoever cancelled the task has already planned anew.
            guard !Task.isCancelled else { return }
            prefetchingSongId = nil
        }
    }

    private func prefetch(songId: String, serverId: UUID) async {
        if await isLocal(songId, serverId: serverId) {
            Logger.player.debug("[PREFETCH] '\(songId, privacy: .public)' already in the phone — skip")
            return
        }

        guard await canPrefetch() else {
            Logger.player.debug("[PREFETCH] '\(songId, privacy: .public)' skipped — cellular guard")
            return
        }

        let authRevision = AuthGate.shared.revision
        let cacheFormat = await MainActor.run { cacheSettings.cacheFormat }
        guard let streamURL = (try? await serverService.makeSwiftSonicClient())?.streamURL(
            id: songId,
            maxBitRate: cacheFormat.subsonicMaxBitRate,
            format: cacheFormat.subsonicFormat
        )?.escapingPlus else {
            Logger.player.debug("[PREFETCH] '\(songId, privacy: .public)' no stream URL — skip")
            return
        }

        let customHeaders: [String: String]
        do {
            customHeaders = try await serverService.activeCredentials().customHeaders
        } catch {
            Logger.player.debug("[PREFETCH] '\(songId, privacy: .public)' credentials unavailable — skip")
            return
        }

        guard !Task.isCancelled else { return }
        do {
            try await downloadAndCache(
                songId: songId,
                serverId: serverId,
                streamURL: streamURL,
                customHeaders: customHeaders,
                authRevision: authRevision,
                using: prefetchSession
            )
            Logger.player.info("[PREFETCH] '\(songId, privacy: .public)' prefetch complete")
        } catch {
            Logger.player.debug("[PREFETCH] '\(songId, privacy: .public)' prefetch failed: \(error.logText, privacy: .public)")
        }
    }

    // MARK: - Crossfade fade engine

    private func cancelFadeTasks() {
        let wasActive = fadeOutTask != nil || fadeInTask != nil || isFadingOut
        fadeOutTask?.cancel()
        fadeOutTask = nil
        fadeInTask?.cancel()
        fadeInTask = nil
        isFadingOut = false
        if wasActive {
            let vol = restoredVolume
            audioPlayer.volume = vol
            Logger.crossfade.info("fade cancelled — volume restored to \(vol, format: .fixed(precision: 2))")
        }
    }

    /// Returns true when the current and next track form a gapless pair (same album, consecutive track numbers).
    /// Nil albumId or track number → not a pair, so crossfade proceeds.
    nonisolated static func isGaplessPair(
        currentAlbumId: String?,
        currentTrackNumber: Int?,
        nextAlbumId: String?,
        nextTrackNumber: Int?
    ) -> Bool {
        guard let cAlbum = currentAlbumId,
              let nAlbum = nextAlbumId,
              let cTrack = currentTrackNumber,
              let nTrack = nextTrackNumber else { return false }
        return cAlbum == nAlbum && nTrack == cTrack + 1
    }

    nonisolated static func shouldStartFadeOut(
        crossfadeDuration: Double,
        remaining: Double,
        hasNext: Bool,
        trackDuration: Double,
        repeatOne: Bool = false
    ) -> Bool {
        guard crossfadeDuration > 0, hasNext else { return false }
        // Repeat-one loops the same track on the same player; there's no second source
        // to mix into, so a fade-out would just produce a silent gap.
        guard !repeatOne else { return false }
        // Skip on short tracks to avoid starting a fade immediately after playback begins.
        guard trackDuration > 2 * crossfadeDuration else { return false }
        return remaining > 0 && remaining <= crossfadeDuration
    }

    // internal: called from tests instead of waiting for the tick
    func checkFadeOutThreshold() async {
        guard !isFadingOut, !isSleepFading else { return }
        guard crossfadeConfig.duration > 0 else { return }
        // The music stops after this song: it plays to its end.
        guard await MainActor.run(body: { state.sleepTimer }) != .endOfTrack else { return }
        let (duration, position, isPlaying, currentIndex, queueCount, repeatMode, title) = await MainActor.run {
            (state.duration, state.position, state.playbackState == .playing,
             state.currentIndex, state.queue.count, state.repeatMode,
             state.currentTrack?.title ?? "?")
        }
        guard isPlaying, duration > 0 else { return }
        let remaining = duration - position
        let D = crossfadeConfig.duration
        let hasNext = currentIndex + 1 < queueCount || repeatMode != .off

        // Log skip reasons only while inside the crossfade window (avoids per-tick spam).
        if remaining > 0 && remaining <= D {
            if !hasNext {
                Logger.crossfade.debug("skip — no-next track (remaining=\(String(format:"%.2f",remaining))s)")
            } else if repeatMode == .one {
                Logger.crossfade.debug("skip — repeat-one (track='\(title, privacy: .public)')")
            } else if duration <= 2 * D {
                Logger.crossfade.debug("skip — short track (duration=\(String(format:"%.1f",duration))s, 2D=\(String(format:"%.1f",2*D))s)")
            }
        }

        guard PlayerService.shouldStartFadeOut(
            crossfadeDuration: D,
            remaining: remaining,
            hasNext: hasNext,
            trackDuration: duration,
            repeatOne: repeatMode == .one
        ) else { return }

        if crossfadeConfig.disableForGapless {
            let (currentSong, nextSong): (DisplayableSong?, DisplayableSong?) = await MainActor.run {
                let nextIndex = state.currentIndex + 1
                return (state.currentTrack, state.queue.indices.contains(nextIndex) ? state.queue[nextIndex] : nil)
            }
            if let current = currentSong, let next = nextSong,
               PlayerService.isGaplessPair(
                   currentAlbumId: current.albumId,
                   currentTrackNumber: current.trackNumber,
                   nextAlbumId: next.albumId,
                   nextTrackNumber: next.trackNumber
               ) {
                Logger.crossfade.debug("skip — gapless pair (track='\(title, privacy: .public)')")
                return
            }
        }

        #if os(iOS)
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType }
        guard !PlayerService.isProblematicRoute(portTypes: outputs) else {
            Logger.crossfade.debug("skip — AirPlay route (track='\(title, privacy: .public)')")
            return
        }
        #endif

        isFadingOut = true
        let userVol = restoredVolume
        Logger.crossfade.info("fade-out START — track='\(title, privacy: .public)' remaining=\(String(format:"%.2f",remaining))s D=\(String(format:"%.1f",D))s targetVol=\(String(format:"%.2f",userVol))->0")
        performFadeOut(duration: remaining)
    }

    nonisolated static func crossfadeVolume(base: Float, progress: Double, phase: CrossfadePhase) -> Float {
        let p = max(0.0, min(1.0, progress))
        switch phase {
        case .fadeOut: return base * Float(cos(p * .pi / 2))
        case .fadeIn:  return base * Float(sin(p * .pi / 2))
        }
    }

    private func performFadeOut(duration: Double) {
        let startVolume = audioPlayer.volume
        let fadeDuration = max(duration, 0.05)
        fadeOutTask = Task { [weak self] in
            guard let self else { return }
            let startTime = Date()
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(startTime)
                let progress = min(elapsed / fadeDuration, 1.0)
                self.audioPlayer.volume = PlayerService.crossfadeVolume(base: startVolume, progress: progress, phase: .fadeOut)
                if progress >= 1.0 { break }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    /// Fades the player volume in over `duration` seconds.
    /// Re-reads `restoredVolume` each tick so a mid-fade slider drag is tracked immediately.
    private func performFadeIn(duration: Double) {
        let fadeDuration = max(duration, 0.05)
        fadeInTask = Task { [weak self] in
            guard let self else { return }
            Logger.crossfade.info("fade-in START vol=0->target=\(self.restoredVolume, format: .fixed(precision: 2))")
            let startTime = Date()
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(startTime)
                let progress = min(elapsed / fadeDuration, 1.0)
                let target = self.restoredVolume
                self.audioPlayer.volume = PlayerService.crossfadeVolume(base: target, progress: progress, phase: .fadeIn)
                if progress >= 1.0 { break }
                try? await Task.sleep(for: .milliseconds(30))
            }
            if !Task.isCancelled {
                let final = self.restoredVolume
                self.audioPlayer.volume = final
                Logger.crossfade.info("fade-in DONE vol=\(final, format: .fixed(precision: 2))")
            }
        }
    }

    #if os(iOS)
    /// Returns true for routes where crossfade volume ramping sounds wrong or causes artefacts.
    /// `.airPlay` is the initial entry; add `.bluetoothA2DP` or `.carAudio` here when needed.
    nonisolated static func isProblematicRoute(portTypes: [AVAudioSession.Port]) -> Bool {
        let problematic: Set<AVAudioSession.Port> = [.airPlay]
        return portTypes.contains(where: { problematic.contains($0) })
    }

    /// Returns true when the route outputs represent a personal listening device whose
    /// disconnection must auto-pause playback (never continue on the built-in speaker).
    /// Includes AirPlay/CarPlay so their disconnects keep today's pause behavior.
    nonisolated static func isPersonalAudioRoute(portTypes: [AVAudioSession.Port]) -> Bool {
        let personal: Set<AVAudioSession.Port> = [
            .headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .airPlay, .carAudio
        ]
        return portTypes.contains(where: { personal.contains($0) })
    }
    #endif

    // MARK: - Play-time accumulator

    /// Closes the current play segment and adds its duration to the accumulator.
    /// Safe to call when paused (currentPlaySegmentStart == nil) — no-op in that case.
    private func finalizePlaySegment() {
        guard let start = currentPlaySegmentStart else { return }
        accumulatedPlayedSeconds += Date().timeIntervalSince(start)
        currentPlaySegmentStart = nil
    }

    /// Resets all per-track accumulator state for the next track.
    /// Call immediately after recordCurrentTrackPlayback() in every transition site.
    private func resetTrackAccumulator(isPlaying: Bool) {
        accumulatedPlayedSeconds = 0
        trackPlayStartDate = Date()
        currentPlaySegmentStart = isPlaying ? Date() : nil
        detector.reset()
    }

    // MARK: - Stats recording

    private func recordCurrentTrackPlayback(trigger: String = "unknown") async {
        guard let song = await MainActor.run(body: { state.currentTrack }),
              let startDate = trackPlayStartDate else { return }
        guard let serverId = await MainActor.run(body: { serverService.state.activeServer?.id }) else { return }

        // Tally the in-progress segment without permanently mutating accumulatedPlayedSeconds
        // (the caller resets the accumulator immediately after this call).
        let segmentContrib = currentPlaySegmentStart.map { Date().timeIntervalSince($0) } ?? 0
        let durationListened = accumulatedPlayedSeconds + segmentContrib
        guard durationListened >= 30 else {
            Logger.player.debug("[STATS] Skip — durationListened=\(durationListened, format: .fixed(precision: 1))s < 30s for '\(song.title, privacy: .public)'")
            return
        }

        let trackDuration = await MainActor.run { state.duration }
        let dto = PlaybackEventDTO(
            trackId: song.id,
            trackTitle: song.title,
            albumId: song.albumId,
            albumTitle: song.albumName,
            artistId: song.artistId,
            artistName: song.artist ?? "",
            genre: song.genre,
            timestamp: startDate,
            durationListened: durationListened,
            trackDuration: trackDuration,
            wasCompleted: wasTrackCompletedNaturally,
            serverId: serverId.uuidString
        )
        await statsService.recordPlayback(dto, trigger: trigger)
        let artistIdForLog = song.artistId ?? "nil"
        let durationForLog = String(format: "%.1f", durationListened)
        let trackDurationForLog = String(format: "%.1f", trackDuration)
        Logger.player.debug(
            "[STATS] Recorded: trigger=\(trigger, privacy: .public) trackId=\(song.id, privacy: .public) artistId=\(artistIdForLog, privacy: .public) durationListened=\(durationForLog, privacy: .public)s trackDuration=\(trackDurationForLog, privacy: .public)s startedAt=\(startDate, privacy: .public) completed=\(self.wasTrackCompletedNaturally, privacy: .public)"
        )
    }

    // MARK: - End of track

    func handleEndOfTrack() async {
        guard !isRestoringSession else {
            Logger.player.warning("[END-OF-TRACK] suppressed — session restore in progress")
            return
        }
        guard !isHandlingEndOfTrack else {
            Logger.player.warning("[END-OF-TRACK] already handling — skipping duplicate")
            return
        }
        isHandlingEndOfTrack = true
        defer { isHandlingEndOfTrack = false }
        let (repeatMode, sleepTimer) = await MainActor.run { (state.repeatMode, state.sleepTimer) }
        if isSleepFading || sleepTimer == .endOfTrack {
            wasTrackCompletedNaturally = true
            await pauseAtEndOfQueue()
            await setSleepTimer(nil)
        } else if repeatMode == .one {
            // Record this completed listen, then restart the same track.
            wasTrackCompletedNaturally = true
            await recordCurrentTrackPlayback(trigger: "repeat_one")
            wasTrackCompletedNaturally = false
            let stored = currentSource
            let replay = if let stored { await replayableSource(stored) } else { MediaSource?.none }
            // Пароль отвергнут, а локальной копии нет: повтор не играет тишину под видом песни.
            if stored != nil, replay == nil {
                await pause()
                return
            }
            resetTrackAccumulator(isPlaying: true)
            if let source = replay {
                currentSource = source
                // Defensive: repeat-one was likely toggled on after fade-out had already started.
                // Stop any in-flight fade tasks and restore volume on the same audioPlayer before
                // restarting, so the looped track isn't silent. Inline cancel (not cancelFadeTasks)
                // to skip the redundant restore log path.
                fadeOutTask?.cancel(); fadeOutTask = nil
                fadeInTask?.cancel(); fadeInTask = nil
                isFadingOut = false
                audioPlayer.volume = restoredVolume
                startEngine(source)
            }
        } else {
            // Signal natural completion — recordCurrentTrackPlayback() reads this in startPlayback().
            wasTrackCompletedNaturally = true
            do {
                try await skipToNext()
            } catch {
                Logger.player.error("[TRANSITION] handleEndOfTrack: skipToNext() failed: \(error.logText, privacy: .public)")
                if case CassetteError.offlineUnavailable = error, await playNearestLocalSong() { return }
                // The song is over and the next one cannot start: silence must not claim to play.
                await pauseAtEndOfQueue()
                if case CassetteError.offlineUnavailable = error {
                    await MainActor.run { toastService.showError("Нет сети, а следующая песня не скачана.") }
                } else {
                    await showPlaybackError(error)
                }
            }
        }
    }

    /// No network and the next song is not in the phone: the music goes on with the nearest one that is.
    private func playNearestLocalSong() async -> Bool {
        let (queue, index, serverId) = await MainActor.run {
            (state.queue, state.currentIndex, serverService.state.activeServer?.id)
        }
        guard let serverId else { return false }
        for next in queue.indices.dropFirst(index + 1) where await isLocal(queue[next].id, serverId: serverId) {
            do {
                try await play(tracks: queue, startIndex: next)
                return true
            } catch {
                Logger.player.error("[TRANSITION] nearest local song failed: \(error.logText, privacy: .public)")
                return false
            }
        }
        return false
    }

    private func isLocal(_ songId: String, serverId: UUID) async -> Bool {
        if await audioStreamCache.cachedURL(forSongId: songId, serverId: serverId) != nil { return true }
        return await downloadService.isDownloaded(songId: songId, serverId: serverId)
    }

    /// The last track of the queue ended naturally with repeat off, or the next one could not start. Stop cleanly AT THE END — no wrap, and no
    /// muted "parking" play of track 1 (that muted play, plus its mute→pause race, was the phantom: a leaked
    /// audio fragment / RCC churn). The queue + current index/track are kept and the position is parked at the
    /// end; `stoppedAtEndOfQueue` makes `resume()` go to the next track, or restart the queue from track 0.
    private func pauseAtEndOfQueue() async {
        // Record the last track's completion (it ended naturally), then reset the accumulators.
        await recordCurrentTrackPlayback(trigger: "end_of_queue")
        wasTrackCompletedNaturally = false
        accumulatedPlayedSeconds = 0
        currentPlaySegmentStart = nil
        trackPlayStartDate = nil

        stopWatchingStart()
        _ = await endAwaitingSound()
        cancelFadeTasks()
        stopProgressTimer()
        stopPositionSaveTimer()
        // The engine is at EOF — stop it (NO parking play) and release the session.
        audioPlayer.stop()
        await endSleepFade()
        #if os(iOS)
        sessionActivationRetryTask?.cancel()
        sessionActivationRetryTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        pendingRestoreInfo = nil
        stoppedAtEndOfQueue = true

        Logger.player.info("[PLAYBACK] End of queue (repeat off) — stopped cleanly at end; resume moves on")

        let duration = await MainActor.run { state.duration }
        await MainActor.run {
            state.playbackState = .paused
            state.position = duration   // park at the very end of the still-selected last track
        }
        await pushPositionSnapshot(rate: 0)
        await saveSession()

        let endTrack = await MainActor.run { state.currentTrack }
        if let endTrack {
            enqueuePlaybackReport(.stopped, track: endTrack, position: duration)
        }
        await syncWidget()
    }

    // MARK: - Delegate callbacks

    /// Called by AudioStreamingDelegate when AudioPlayer's state changes. `change` numbers the engine's
    /// changes in their real order: each arrives in its own Task and may overtake the one before, and a
    /// `.bufferring` handled after the `.playing` that followed it would leave the wait shown for the
    /// whole song. The wait follows only the newest; nil (tests) always applies.
    func handleAudioStateChanged(_ newState: AudioPlayerState, change: Int? = nil) async {
        if let change {
            if change > lastEngineChange {
                lastEngineChange = change
                await updateSoundWait(for: newState)
            }
        } else {
            await updateSoundWait(for: newState)
        }
        switch newState {
        case .playing:
            guard let info = pendingRestoreInfo else { break }
            pendingRestoreInfo = nil
            // Seek while engine is running — processSource() is a no-op when paused.
            // Skip if stream is not seekable (Ogg Vorbis, live radio) or position is at start.
            if audioPlayer.isSeekable && info.seekTime > 1 {
                audioPlayer.seek(to: info.seekTime)
            }
            guard info.pause else {
                isRestoringSession = false
                break
            }
            // Give processSeekTime() 150 ms to clear the render buffer and reopen
            // the HTTP connection at the correct byte offset before pausing.
            // Stored so resume() can cancel the deferred pause via task.cancel().
            restorePauseTask = Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                self.restorePauseTask = nil
                self.audioPlayer.pause()
                self.audioPlayer.volume = self.restoredVolume
                self.isMutedForRestore = false
                await MainActor.run { self.state.playbackState = .paused }
                self.stopProgressTimer()
                self.isRestoringSession = false
                Logger.player.info("[RESTORE] seek landed — paused at \(self.audioPlayer.progress, format: .fixed(precision: 1))s")
            }
        case .error:
            Logger.player.error("[PLAYER] AudioStreaming entered error state")
            let isLive = await MainActor.run { state.isLiveStream }
            if isLive {
                let name = await MainActor.run { state.currentRadio?.name ?? "" }
                await handleLiveStreamFailure(stationName: name, error: nil)
            } else {
                await MainActor.run { state.playbackState = .error(.timeout) }
                await pushPositionSnapshot(rate: 0.0)
            }
        default:
            break
        }
    }

    /// Called by AudioStreamingDelegate on unexpected errors.
    func handleAudioError(_ error: AudioPlayerError) async {
        Logger.player.error("[PLAYER] AudioStreaming unexpected error: \(error.localizedDescription, privacy: .public)")
        stopWatchingStart()
        _ = await endAwaitingSound()
        let isLive = await MainActor.run { state.isLiveStream }
        if isLive {
            let name = await MainActor.run { state.currentRadio?.name ?? "" }
            await handleLiveStreamFailure(stationName: name, error: nil)
        } else {
            finalizePlaySegment()
            stopProgressTimer()
            await MainActor.run {
                state.playbackState = .error(.timeout)
                toastService.showError(UserFacingError.playbackFailed.displayMessage)
            }
            await pushPositionSnapshot(rate: 0.0)
            await syncWidget()
        }
    }

    // MARK: - Starting the engine

    /// Every start of a song: opens the wait for its sound and watches that it comes.
    private func startEngine(_ source: MediaSource) {
        hasSounded = false
        // Before play(): the engine's .playing must find the wait already open, or it would never close.
        beginAwaitingSound()
        audioPlayer.play(url: source.url, headers: source.customHeaders)
        startWatchdogTask?.cancel()
        startWatchdogTask = Task { [weak self, startRetryDelays] in
            for (attempt, delay) in startRetryDelays.enumerated() {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                if attempt + 1 < startRetryDelays.count {
                    await self.retryStart()
                } else {
                    await self.giveUpStart()
                }
            }
        }
        lastStartWatch = startWatchdogTask
    }

    private func stopWatchingStart() {
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
    }

    /// Asks for the same song again; the watchdog goes on counting.
    private func retryStart() async {
        guard !hasSounded, let stored = currentSource else { return }
        let request = playRequest
        guard let source = await replayableSource(stored),
              !hasSounded, startWatchdogTask != nil, request == playRequest else { return }
        Logger.player.info("[START] still silent — asking for the song again")
        currentSource = source
        audioPlayer.play(url: source.url, headers: source.customHeaders)
    }

    /// Out of attempts: an honest pause instead of an endless spinner. Play starts the song over.
    private func giveUpStart() async {
        guard !hasSounded, startWatchdogTask != nil else { return }
        Logger.player.error("[START] no sound after every attempt — paused")
        // Not cancelled by pause(): this runs inside the task, and a cancelled task saves nothing.
        startWatchdogTask = nil
        let request = playRequest
        await pause()
        // Another start came meanwhile: neither the stop nor the words are about it.
        guard request == playRequest, startWatchdogTask == nil else { return }
        audioPlayer.stop()
        await MainActor.run { toastService.showError("Песня не загрузилась: нет связи с сервером.") }
    }

    // MARK: - Waiting for sound

    /// The engine's word on sound: `.bufferring` opens the wait (underrun, or a start the player did
    /// not open itself), `.playing` and every stop close it. `playbackState` is never touched here.
    private func updateSoundWait(for engineState: AudioPlayerState) async {
        switch engineState {
        case .bufferring:
            // The muted seek of a restore that ends paused is not a wait the listener hears.
            guard pendingRestoreInfo?.pause != true else { return }
            // Silence is not listening: it must not count towards the scrobble.
            finalizePlaySegment()
            beginAwaitingSound()
        case .running:
            break
        default:
            if engineState == .playing {
                hasSounded = true
                stopWatchingStart()
                if currentPlaySegmentStart == nil, trackPlayStartDate != nil { currentPlaySegmentStart = Date() }
            }
            // Sound is back after a visible wait: the lock screen clock runs again.
            if await endAwaitingSound(), engineState == .playing {
                await pushPositionSnapshot()
            }
        }
    }

    /// Opens the wait for sound. Idempotent: the grace period runs from the first call (play() opens
    /// it before resolving, startPlayback() again before the engine starts).
    private func beginAwaitingSound() {
        guard !isAwaitingSound else { return }
        isAwaitingSound = true
        soundWait &+= 1
        let wait = soundWait
        let delay = bufferingIndicatorDelay
        bufferingTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            await self.showAwaitingSound(wait)
        }
    }

    private func showAwaitingSound(_ wait: Int) async {
        guard isAwaitingSound, wait == soundWait else { return }
        await MainActor.run { state.isBuffering = true }
        // The wait may have closed during the hop; the close pushes the right rate itself.
        guard isAwaitingSound, wait == soundWait else { return }
        await pushPositionSnapshot(rate: 0)
    }

    /// Closes the wait. True when it had been shown (`state.isBuffering` was on).
    private func endAwaitingSound() async -> Bool {
        guard isAwaitingSound else { return false }
        isAwaitingSound = false
        bufferingTask?.cancel()
        return await MainActor.run {
            let wasShown = state.isBuffering
            state.isBuffering = false
            return wasShown
        }
    }

    // MARK: - Next track artwork pre-load

    private func preloadNextTrackArtwork() {
        Task {
            let (queue, currentIndex) = await MainActor.run { (state.queue, state.currentIndex) }
            let nextIndex = currentIndex + 1
            guard nextIndex < queue.count else { return }
            let nextTrack = queue[nextIndex]
            await artworkImageCache.load(coverArtId: nextTrack.coverArtId ?? nextTrack.id)
        }
    }

    // MARK: - Artwork / NowPlaying helpers

    private func resolveArtworkURL(for song: DisplayableSong) async -> URL? {
        guard let client = try? await serverService.makeSwiftSonicClient() else { return nil }
        let artId = song.coverArtId ?? song.id
        return client.coverArtURL(id: artId, size: 600)?.escapingPlus
    }

    // MARK: - Cache download helpers

    /// Downloads the track from its stream URL and stores it in AudioStreamCache.
    /// Uses URLSession.download for disk-streaming efficiency (temp file → read → store).
    private func downloadAndCache(
        songId: String,
        serverId: UUID,
        streamURL: URL,
        customHeaders: [String: String],
        authRevision: Int,
        using session: URLSession
    ) async throws {
        // Адрес собран со старым паролем или пароль отвергнут: в сеть не идём.
        guard !AuthGate.shared.isClosed, AuthGate.shared.revision == authRevision else {
            throw CassetteError.credentialsRejected
        }
        var request = URLRequest(url: streamURL)
        for (key, value) in customHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (tempURL, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            struct CacheDownloadError: Error, Sendable { let statusCode: Int }
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw CacheDownloadError(statusCode: code)
        }

        // Never commit a poisoned payload (Subsonic error-as-200 envelope, empty or
        // truncated body) — a broken cache file plays as silence through FileAudioSource.
        try AudioResponseValidator.validate(fileAt: tempURL, response: response, songId: songId, logger: Logger.cache,
                                            authRevision: authRevision)

        let data = try Data(contentsOf: tempURL)
        let ext = streamURL.pathExtension
        let mimeType = response.mimeType ?? (ext.isEmpty ? "audio/mpeg" : "audio/\(ext)")

        _ = try await audioStreamCache.store(
            data: data,
            forSongId: songId,
            serverId: serverId,
            mimeType: mimeType
        )

        Logger.player.info("Cached '\(songId, privacy: .public)' from stream (\(data.count) bytes, \(mimeType, privacy: .public))")
    }

    // MARK: - NowPlaying position push

    /// Enqueues a best-effort server report while preserving local playback responsiveness and event order.
    private func enqueuePlaybackReport(
        _ state: PlaybackReportState,
        track: DisplayableSong,
        position: TimeInterval
    ) {
        let previous = playbackReportTask
        let positionMs = Self.playbackReportPositionMilliseconds(position)
        playbackReportTask = Task { [libraryService] in
            _ = await previous?.result
            await libraryService.reportPlayback(songId: track.id, positionMs: positionMs, state: state)
        }
    }

    nonisolated static func playbackReportPositionMilliseconds(_ position: TimeInterval) -> Int {
        guard position.isFinite else { return 0 }
        let milliseconds = max(0, position * 1000)
        guard milliseconds < Double(Int.max) else { return Int.max }
        return Int(milliseconds.rounded())
    }

    /// Pushes a position-only snapshot when track metadata hasn't changed (pause/resume/seek).
    private func pushPositionSnapshot(rate: Float? = nil) async {
        let (track, isLiveStream, position, playbackState, duration) = await MainActor.run {
            (state.currentTrack, state.isLiveStream, state.position, state.playbackState, state.duration)
        }

        let resolvedRate: Float
        if let rate {
            resolvedRate = rate
        } else if case .playing = playbackState {
            resolvedRate = 1.0
        } else {
            resolvedRate = 0.0
        }

        guard let track else {
            // A radio has no track, position or duration, but its pause and resume must still reach
            // the lock screen: without the rate, a paused radio keeps showing as playing.
            if isLiveStream {
                await nowPlayingService?.pushPlaybackRate(resolvedRate)
            }
            return
        }

        let clampedPosition = duration > 0 ? min(position, duration) : position
        let snapshot = NowPlayingSnapshot(
            title: track.title,
            artist: track.artist,
            album: track.albumName,
            duration: duration,
            position: clampedPosition,
            playbackRate: resolvedRate,
            artworkURL: nil,
            artworkHeaders: [:],
            coverArtId: nil,
            isLiveStream: false,
            radioStationName: nil,
            songId: track.id
        )
        await nowPlayingService?.update(with: snapshot)
    }

    /// Called from the progress timer to keep MPNowPlayingInfoCenter in sync.
    /// Guards ensure we only push during live playback — not during transitions, live streams,
    /// or when elapsed is out of range — so we never send a stale or impossible position.
    private func periodicNowPlayingPush(elapsed: TimeInterval) async {
        let (playbackState, duration, isLiveStream, hasTrack, isBuffering) = await MainActor.run {
            (state.playbackState, state.duration, state.isLiveStream, state.currentTrack != nil, state.isBuffering)
        }
        // While waiting for sound the lock screen holds rate 0 (showAwaitingSound).
        guard case .playing = playbackState, !isLiveStream, hasTrack, !isBuffering else { return }
        guard elapsed >= 0, duration > 0, elapsed <= duration else { return }
        await nowPlayingService?.pushPosition(elapsed: elapsed, rate: 1.0, duration: duration)
    }

    // nonisolated: safe — only called during app termination
    nonisolated func stopAudioEngineSync() {
        audioPlayer.stop()
    }
}

// MARK: - iOS Audio Session

#if os(iOS)
extension PlayerService {
    /// Posts the `.playback` category on the shared session and reports whether it took.
    ///
    /// No options are passed, deliberately. `.playback` already routes to AirPlay and to
    /// Bluetooth A2DP implicitly, and `.allowBluetoothHFP` is only legal with `.playAndRecord`
    /// or `.record` — passing it with `.playback` makes the call fail with OSStatus -50 on every
    /// device, which left the session unconfigured and re-attempted on every track transition.
    ///
    /// Does NOT activate the session: activation with `.playback` interrupts any other app's
    /// audio, which must not happen merely because Cassette launched.
    nonisolated static func postPlaybackCategory() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback)
            AudioSessionLog.log("[SESSION] setCategory ok \(AudioSessionLog.sessionSummary(session))")
            return true
        } catch {
            AudioSessionLog.log("[SESSION] setCategory FAILED \(AudioSessionLog.describe(error: error)) \(AudioSessionLog.sessionSummary(session))")
            return false
        }
    }

    func configureAudioSessionIfNeeded() {
        do {
            let session = AVAudioSession.sharedInstance()
            // Normally a no-op: the category is posted once in `init` before the engine is built.
            // Kept as a retry path for the rare case where that early call failed.
            if !audioSessionConfigured {
                audioSessionConfigured = Self.postPlaybackCategory()
            }
            // Always call setActive(true) — iOS may have deactivated the session during a
            // background interruption (phone call, Siri, other audio app) even after a
            // successful initial setup. Without this, resume() silently fails on the lock screen.
            do {
                try session.setActive(true)
            } catch {
                AudioSessionLog.log("[SESSION] setActive(true) FAILED origin=\(PlaybackCommandOrigin.current.rawValue) interruptionOpen=\(diagnosticInterruptionOpen) \(AudioSessionLog.describe(error: error)) \(AudioSessionLog.activitySummary(session))")
                throw error
            }
            AudioSessionLog.log("[SESSION] setActive(true) ok origin=\(PlaybackCommandOrigin.current.rawValue) interruptionOpen=\(diagnosticInterruptionOpen) \(AudioSessionLog.activitySummary(session))")
        } catch let error as NSError {
            if error.code == -50 {
                // Code=-50 on setActive: the session is momentarily busy (a route change or
                // another app releasing it) — retry after a short delay.
                Logger.player.warning("AVAudioSession setActive Code=-50, retrying in 0.5s")
                sessionActivationRetryTask = Task {
                    try? await Task.sleep(for: .seconds(0.5))
                    guard !Task.isCancelled else { return }
                    do {
                        try AVAudioSession.sharedInstance().setActive(true)
                        AudioSessionLog.log("[SESSION] -50 retry setActive(true) ok — engine not restarted by the retry")
                    } catch {
                        AudioSessionLog.log("[SESSION] -50 retry setActive(true) FAILED \(AudioSessionLog.describe(error: error))")
                    }
                }
            } else {
                Logger.player.error("Failed to configure AVAudioSession: \(error.logText, privacy: .public)")
            }
        }
        if interruptionObserver == nil {
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: AVAudioSession.sharedInstance(),
                queue: .main
            ) { [weak self] notification in
                guard let self else { return }
                let seq = AudioSessionLog.nextSequence()
                AudioSessionLog.log("[RECV #\(seq)] interruption \(AudioSessionLog.describeInterruption(notification.userInfo))")
                Task { await self.handleAudioSessionInterruption(notification, seq: seq) }
            }
        }
        if routeChangeObserver == nil {
            routeChangeObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: AVAudioSession.sharedInstance(),
                queue: .main
            ) { [weak self] notification in
                guard let self else { return }
                let seq = AudioSessionLog.nextSequence()
                // Logged before the guard so an unparseable reason is visible instead of silently dropped.
                AudioSessionLog.log("[RECV #\(seq)] route \(AudioSessionLog.describeRouteChange(notification.userInfo)) \(AudioSessionLog.activitySummary())")
                guard let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let changeReason = AVAudioSession.RouteChangeReason(rawValue: reason) else { return }
                // AVAudioSessionRouteDescription is not Sendable — extract the previous
                // route's port types here on the main queue before hopping to the actor.
                let previousOutputs = (notification.userInfo?[AVAudioSessionRouteChangePreviousRouteKey]
                    as? AVAudioSessionRouteDescription)?.outputs.map(\.portType) ?? []
                Task { await self.handleRouteChange(changeReason, previousOutputs: previousOutputs, seq: seq) }
            }
        }
        // Diagnostics only (AudioSessionLog): these log and never react. Media-services resets would explain a
        // player that stays dead; the iOS 27 notifications replace the interruption one we rely on.
        if diagnosticObservers.isEmpty {
            var names = AudioSessionLog.observedOnlyNotificationNames
            if #available(iOS 27.0, *) {
                names += AudioSessionLog.iOS27SessionNotificationNames
            }
            diagnosticObservers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { notification in
                    AudioSessionLog.log("[OBSERVED #\(AudioSessionLog.nextSequence())] \(AudioSessionLog.describeObservedOnly(notification)) \(AudioSessionLog.activitySummary())")
                }
            }
        }
    }

    // internal: accessible from tests via @testable import
    func handleAudioSessionInterruption(_ notification: Notification, seq: Int = 0) async {
        guard let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            AudioSessionLog.log("[INTERRUPTION #\(seq)] unparseable type — ignored")
            return
        }

        switch type {
        case .began:
            // Record route-disconnect interruptions (AirPods in case) before any early
            // return — .ended must never auto-resume those onto the built-in speaker.
            interruptionWasRouteDisconnect = (notification.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionReason.init(rawValue:)) == .routeDisconnected
            diagnosticInterruptionOpen = true
            // Same single MainActor hop as before; the extra fields only feed the diagnostic line.
            let (playbackState, hasTrack, hasRadio) = await MainActor.run {
                (state.playbackState, state.currentTrack != nil, state.currentRadio != nil)
            }
            // The queue is over and the wave is on its way: it must not start in the middle of a call.
            if isAwaitingWave { await pause() }
            let isPlaying = playbackState == .playing
            AudioSessionLog.log("[INTERRUPTION #\(seq)] began reason=\(AudioSessionLog.describe(interruptionReason: notification.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt)) routeDisconnectFlag=\(interruptionWasRouteDisconnect) playbackState=\(playbackState) track=\(hasTrack) radio=\(hasRadio) engine=\(audioPlayer.state) engineRunning=\(audioPlayer.isEngineRunning) \(AudioSessionLog.activitySummary()) → \(isPlaying ? "pausing" : "early return: not playing, nothing paused")")
            guard isPlaying else { return }
            interruptedWhilePlaying = true
            // A silent start must not ask for its song again in the middle of a call.
            stopWatchingStart()
            finalizePlaySegment()
            // Cancel any active crossfade before the OS steals audio focus.
            cancelFadeTasks()
            audioPlayer.pause()
            await MainActor.run { state.playbackState = .paused }
            stopProgressTimer()
            // Same rate 0 as pause(): without it the lock screen, and a car's screen, keep showing
            // "playing", and the first press on play is spent sending a pause.
            await pushPositionSnapshot(rate: 0.0)
            await saveSession()
            await syncWidget()
            Logger.player.info("[INTERRUPTION] began — paused playback")
            AudioSessionLog.log("[INTERRUPTION #\(seq)] began — paused engine=\(audioPlayer.state) engineRunning=\(audioPlayer.isEngineRunning) now-playing rate=0 pushed")

        case .ended:
            let shouldResume = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .flatMap { AVAudioSession.InterruptionOptions(rawValue: $0) }
                .map { $0.contains(.shouldResume) } ?? false
            let wasRouteDisconnect = interruptionWasRouteDisconnect
            interruptionWasRouteDisconnect = false
            let beganSeen = diagnosticInterruptionOpen
            diagnosticInterruptionOpen = false
            Logger.player.info("[INTERRUPTION] ended — shouldResume=\(shouldResume, privacy: .public) routeDisconnect=\(wasRouteDisconnect, privacy: .public)")
            AudioSessionLog.log("[INTERRUPTION #\(seq)] ended options=\(AudioSessionLog.describe(interruptionOptions: notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)) shouldResume=\(shouldResume) routeDisconnectFlag=\(wasRouteDisconnect) beganSeen=\(beganSeen) engine=\(audioPlayer.state) engineRunning=\(audioPlayer.isEngineRunning) \(AudioSessionLog.activitySummary()) → wasPlaying=\(interruptedWhilePlaying) \(shouldResume && interruptedWhilePlaying && !wasRouteDisconnect ? "resume()" : shouldResume ? "stay paused: route-disconnect flag or nothing was playing" : "stay paused: no shouldResume")")
            let wasPlaying = interruptedWhilePlaying
            interruptedWhilePlaying = false
            // The sleep timer ran out during the call: the music must not come back at night.
            if shouldResume, wasPlaying, !wasRouteDisconnect, await !dropExpiredSleepTimer() {
                await PlaybackCommandOrigin.$current.withValue(.interruption) {
                    await resume()
                }
            } else {
                Logger.player.info("[INTERRUPTION] ended — staying paused")
            }

        @unknown default:
            AudioSessionLog.log("[INTERRUPTION #\(seq)] unknown type \(typeValue) — ignored")
        }
    }

    // internal: accessible from tests via @testable import
    func handleRouteChange(
        _ reason: AVAudioSession.RouteChangeReason,
        previousOutputs: [AVAudioSession.Port] = [],
        seq: Int = 0
    ) async {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            .map { $0.portType.rawValue }
            .joined(separator: ",")
        Logger.player.info("[ROUTE] routeChange reason=\(reason.logDescription, privacy: .public) outputs=[\(outputs, privacy: .public)]")
        AudioSessionLog.log("[ROUTE #\(seq)] reason=\(AudioSessionLog.describe(routeChangeReason: reason.rawValue)) previous=\(AudioSessionLog.describe(ports: previousOutputs.map(\.rawValue))) interruptionOpen=\(diagnosticInterruptionOpen) engine=\(audioPlayer.state) \(AudioSessionLog.activitySummary())")

        switch reason {
        case .oldDeviceUnavailable:
            // Personal listening device went away (AirPods in case, headphones unplugged).
            // Do NOT gate on .playing — the routeDisconnected interruption (iOS 17+) may
            // already have flipped playbackState to .paused while the engine and session
            // are still primed to resume on the speaker. pause() is idempotent and also
            // deactivates the session, which is what actually prevents speaker playback.
            guard previousOutputs.isEmpty
                || PlayerService.isPersonalAudioRoute(portTypes: previousOutputs) else {
                AudioSessionLog.log("[ROUTE #\(seq)] → no pause: previous route is not a personal device")
                break
            }
            // Same single MainActor hop as before; the extra fields only feed the diagnostic line.
            let (hasActiveTrack, hasTrack, hasRadio, playbackState) = await MainActor.run {
                (state.currentTrack != nil && state.playbackState != .idle,
                 state.currentTrack != nil, state.currentRadio != nil, state.playbackState)
            }
            AudioSessionLog.log("[ROUTE #\(seq)] → \(hasActiveTrack ? "pause()" : "no pause: no active track") track=\(hasTrack) radio=\(hasRadio) playbackState=\(playbackState)")
            if hasActiveTrack {
                await PlaybackCommandOrigin.$current.withValue(.route) {
                    await pause()
                }
            }

        case .newDeviceAvailable, .routeConfigurationChange:
            // On pause the session is not ours to take: activating it cuts off another app's podcast.
            guard await MainActor.run(body: { state.playbackState == .playing }) else {
                AudioSessionLog.log("[ROUTE #\(seq)] → session left alone: nothing plays")
                break
            }
            // do/catch instead of try? only to log the outcome; the error is still ignored.
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                AudioSessionLog.log("[ROUTE #\(seq)] → setActive(true) ok interruptionOpen=\(diagnosticInterruptionOpen)")
            } catch {
                AudioSessionLog.log("[ROUTE #\(seq)] → setActive(true) FAILED interruptionOpen=\(diagnosticInterruptionOpen) \(AudioSessionLog.describe(error: error))")
            }

        default:
            AudioSessionLog.log("[ROUTE #\(seq)] → ignored")
        }
    }
}
#endif

// MARK: - AudioStreamingDelegate

/// Bridges AudioPlayerDelegate callbacks (dispatched on main via asyncOnMain) to PlayerService (actor).
final class AudioStreamingDelegate: AudioPlayerDelegate, @unchecked Sendable {
    weak var service: PlayerService?
    /// Counts engine state changes; touched only on main, where AudioStreaming calls the delegate.
    private var stateChanges = 0

    func audioPlayerDidStartPlaying(player: AudioPlayer, with entryId: AudioEntryId) {}

    func audioPlayerDidFinishBuffering(player: AudioPlayer, with entryId: AudioEntryId) {}

    func audioPlayerStateChanged(
        player: AudioPlayer,
        with newState: AudioPlayerState,
        previous: AudioPlayerState
    ) {
        AudioSessionLog.log("[ENGINE] \(previous) → \(newState) engineRunning=\(player.isEngineRunning)")
        // [DIAG] Correlate with [NET-COVER] logs: underrun while cover fetches are in flight
        // confirms bandwidth starvation; underrun with no concurrent covers points elsewhere.
        if newState == .bufferring && previous == .playing {
            Logger.player.warning("[NET-AUDIO] buffer underrun — state: playing → bufferring")
        }
        guard let service else { return }
        stateChanges += 1
        let change = stateChanges
        Task { await service.handleAudioStateChanged(newState, change: change) }
    }

    func audioPlayerDidFinishPlaying(
        player: AudioPlayer,
        entryId: AudioEntryId,
        stopReason: AudioPlayerStopReason,
        progress: Double,
        duration: Double
    ) {
        AudioSessionLog.log("[ENGINE] finished stopReason=\(stopReason) progress=\(progress)s duration=\(duration)s")
        // Only natural completions (eof) trigger end-of-track handling.
        // User-initiated play() or stop() arrive with .userAction / .none.
        guard let service, stopReason == .eof else { return }
        Task { await service.handleEndOfTrack() }
    }

    func audioPlayerUnexpectedError(player: AudioPlayer, error: AudioPlayerError) {
        AudioSessionLog.log("[ENGINE] unexpected error \(error) state=\(player.state) engineRunning=\(player.isEngineRunning)")
        guard let service else { return }
        Task { await service.handleAudioError(error) }
    }

    func audioPlayerDidCancel(player: AudioPlayer, queuedItems: [AudioEntryId]) {}

    func audioPlayerDidReadMetadata(player: AudioPlayer, metadata: [String: String]) {}
}

// MARK: - iOS logging helpers (file-private)

#if os(iOS)
private extension AVAudioSession.RouteChangeReason {
    nonisolated var logDescription: String {
        switch self {
        case .unknown: return "unknown"
        case .newDeviceAvailable: return "newDeviceAvailable"
        case .oldDeviceUnavailable: return "oldDeviceUnavailable"
        case .categoryChange: return "categoryChange"
        case .override: return "override"
        case .wakeFromSleep: return "wakeFromSleep"
        case .noSuitableRouteForCategory: return "noSuitableRouteForCategory"
        case .routeConfigurationChange: return "routeConfigurationChange"
        @unknown default: return "unknown(\(rawValue))"
        }
    }
}
#endif
