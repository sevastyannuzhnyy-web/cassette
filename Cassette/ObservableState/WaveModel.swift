import Foundation
import Observation
import OSLog

/// Состояние и действия экрана «Волна» (docs/wave-api.md). Единственный вход UI в волну:
/// экран, рейка, полоса плеера и iOS-плашка «Курс» зовут только эти методы.
/// Сидит в AppContainer (`waveModel`), читается через `appContainer?.waveModel`.
@Observable
@MainActor
final class WaveModel {
    enum Phase: Equatable {
        case idle           // волна ни разу не включалась в этой сессии: экран «Включить волну»
        case loading        // первый /map + /state или переподключение
        case ready          // есть state, очередь играет или на паузе
        case failed(String) // сервер недоступен: текст для человека, кнопка «Повторить» зовёт retry()
    }

    private(set) var phase: Phase = .idle
    /// Карта библиотеки по альбомам; кэшируется, обновляется по ETag.
    private(set) var map: WaveMap?
    /// Последний ответ сервера. queue[0] = с чего волна начнёт или что сервер считает текущим;
    /// пока волна играет, текущий на экране — `playing`.
    private(set) var state: WaveState?
    /// Идёт /ask: поле словами показывает ожидание, повторная отправка заблокирована.
    private(set) var isAsking = false
    /// Курс, пока человек тянет точку (до отпускания), чтобы карта двигалась без сети.
    var draftCourse: (x: Double, y: Double)?
    /// Набранное в «Скажи словами» и не отправленное: одно на лист курса с вкладки, из плеера и Mac,
    /// переживает закрытие листа. Пустеет после ответа сервера на «Отправить» или по «Очистить».
    var askDraft = ""
    /// True, когда текущее воспроизведение запущено волной (а не альбомом/плейлистом).
    private(set) var isPlayingWave = false
    /// prepare не дотянул state или свежую карту: сервер не ответил, recover() дотянет.
    private(set) var prepareFailed = false
    /// Волна в ошибке, а Navidrome отвечает: экран предлагает перемешать медиатеку.
    private(set) var canShuffleLibrary = false

    /// Трек, на котором стоит плеер, пока волна у него. Меняется, как только плеер сдвинул индекс
    /// (до загрузки звука и до ответа сервера), поэтому экран меняется по нажатию и не откатывается.
    private(set) var playing: WaveTrack?

    /// Что играет: пока волна у плеера — его трек, иначе голова очереди сервера («Начнёт с»).
    var current: WaveTrack? { Self.current(queue: state?.queue ?? [], playing: isPlayingWave ? playing : nil) }
    var upNext: [WaveTrack] { Self.upNext(queue: state?.queue ?? [], after: current) }

    /// Играющий трек в свежей версии из очереди сервера, если он там есть.
    nonisolated static func current(queue: [WaveTrack], playing: WaveTrack?) -> WaveTrack? {
        guard let playing else { return queue.first }
        return queue.first { $0.id == playing.id } ?? playing
    }

    /// После играющего: хвост очереди за ним; если его в очереди нет (вернулись назад, сервер его уже
    /// выкинул) — вся очередь, её же replaceTail ставит плееру следом.
    nonisolated static func upNext(queue: [WaveTrack], after current: WaveTrack?) -> [WaveTrack] {
        guard let current, let index = queue.firstIndex(where: { $0.id == current.id }) else {
            return current == nil ? Array(queue.dropFirst()) : queue
        }
        return Array(queue[(index + 1)...])
    }

    /// Лайк текущего трека = звезда Navidrome. FavoritesService не observable: likeRevision меняется
    /// после toggleLike и на каждое .cassetteFavoriteDidChange, чтобы экран перечитал.
    var isCurrentLiked: Bool {
        _ = likeRevision
        guard let favorites, let id = current?.id else { return false }
        return favorites.isFavorite(itemType: .song, itemId: id)
    }
    private var likeRevision = 0

    /// Звезда любой песни, с той же перерисовкой, что и isCurrentLiked (плеер, когда играет не волна).
    func isLiked(songId: String) -> Bool {
        _ = likeRevision
        return favorites?.isFavorite(itemType: .song, itemId: songId) ?? false
    }

    nonisolated static let authFailedMessage = "Сервер не принял вход. Проверь логин и пароль сервера в настройках."
    nonisolated static let unavailableMessage = "Сервер волны недоступен. Проверь подключение и попробуй ещё раз."

    /// Конец трека считается естественным, если плеер ушёл с него не раньше чем за столько секунд до конца
    /// (позиция обновляется раз в 500 мс, кроссфейд конец не сдвигает).
    nonisolated static let naturalEndTolerance: TimeInterval = 2

    @ObservationIgnored private let client: WaveClient?
    @ObservationIgnored private let player: (any PlayerServiceProtocol)?
    @ObservationIgnored private let favorites: (any FavoritesServiceProtocol)?
    @ObservationIgnored private let toast: ToastService?
    /// Отвечает ли Navidrome (ping через SwiftSonic), когда не отвечает волна.
    @ObservationIgnored private let libraryReachable: (@MainActor () async -> Bool)?
    /// Автоповтор не чаще раза за столько секунд.
    @ObservationIgnored private let recoveryInterval: TimeInterval
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var lastRecovery: Date?
    @ObservationIgnored private var isPreparing = false
    @ObservationIgnored private var hasFreshMap = false

    // Отбрасывание поздних ответов: epoch меняется при входе в волну и уходе из неё, actionSeq на
    // каждое действие человека, eventSeq на каждое событие синхронизации.
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var actionSeq = 0
    @ObservationIgnored private var eventSeq = 0

    // Синхронизация с плеером.
    @ObservationIgnored private var waveIds: Set<String> = []
    /// queue[0] плеера в момент, когда волна поставила свою очередь; другая голова = очередь заменили.
    @ObservationIgnored private var anchorId: String?
    @ObservationIgnored private var lastTrackId: String?
    @ObservationIgnored private var lastIndex = 0
    @ObservationIgnored private var lastPosition: TimeInterval = 0
    @ObservationIgnored private var lastDuration: TimeInterval = 0
    /// Пока волна сама зовёт play(), промежуточные состояния плеера не события.
    @ObservationIgnored private var isDrivingPlayer = false
    /// Трек, ушедший по «Не нравится»: skipped за него не шлётся.
    @ObservationIgnored private var dislikedId: String?
    @ObservationIgnored private var isObserving = false
    /// Все треки волны, что приходили в очереди: «Назад» уводит на трек, которого в очереди уже нет.
    @ObservationIgnored private var knownTracks: [String: WaveTrack] = [:]
    /// Звезда играющего трека волны, какой её видели последний раз: звезду поставили в другом месте
    /// (⌘L, полоса плеера) → сравнение с ней даёт liked/unliked.
    @ObservationIgnored private var knownLike: (id: String, liked: Bool)?
    /// Идёт свой toggleLike: его событие шлёт он сам, уведомление о звезде посреди него не событие.
    @ObservationIgnored private var isTogglingLike = false
    @ObservationIgnored nonisolated(unsafe) private var favoritesObserver: (any NSObjectProtocol)?

    /// Хвост цепочки событий /event (идут строго по очереди). Тесты ждут его.
    @ObservationIgnored private(set) var eventTask: Task<Void, Never>?
    /// Хвост цепочки правок очереди плеера.
    @ObservationIgnored private(set) var tailTask: Task<Void, Never>?
    /// Проверка Navidrome после ошибки волны. Тесты ждут её.
    @ObservationIgnored private(set) var libraryProbeTask: Task<Void, Never>?

    /// Без зависимостей (превью): методы ничего не делают.
    init() {
        client = nil
        player = nil
        favorites = nil
        toast = nil
        libraryReachable = nil
        recoveryInterval = 0
        now = Date.init
    }

    init(
        client: WaveClient,
        playerService: any PlayerServiceProtocol,
        favoritesService: any FavoritesServiceProtocol,
        toastService: ToastService,
        libraryReachable: (@MainActor () async -> Bool)? = nil,
        recoveryInterval: TimeInterval = 10,
        now: @escaping () -> Date = Date.init
    ) {
        self.client = client
        self.player = playerService
        self.favorites = favoritesService
        self.toast = toastService
        self.libraryReachable = libraryReachable
        self.recoveryInterval = recoveryInterval
        self.now = now
        // Постят с главного потока (FavoritesService через MainActor.run), object всегда nil.
        favoritesObserver = NotificationCenter.default.addObserver(
            forName: .cassetteFavoriteDidChange, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            if Thread.isMainThread {
                MainActor.assumeIsolated { self.favoritesDidChange() }
            } else {
                Task { @MainActor in self.favoritesDidChange() }
            }
        }
    }

    deinit {
        if let favoritesObserver { NotificationCenter.default.removeObserver(favoritesObserver) }
    }

    // MARK: - Actions

    /// «Включить волну»: грузит карту и state, начинает играть queue[0] через PlayerService.
    func start() async {
        guard client != nil, phase != .loading else { return }
        if phase == .ready, isPlayingWave { return }
        await load(continuePlaying: false)
    }

    /// Экран открыт до «Включить волну»: карта (сначала из кэша) и state, чтобы показать,
    /// с чего начнётся волна. Ничего не играет; если за это время нажали «Включить», state не трогает.
    /// Сервер не ответил: prepareFailed, и следующий вызов (recover, снова открытый экран) дотянет недостающее.
    func prepare() async {
        guard let client, phase == .idle, !isPreparing, state == nil || !hasFreshMap else { return }
        isPreparing = true
        defer { isPreparing = false }
        if map == nil { map = await client.cachedMap() }
        var failed = false
        if state == nil {
            do {
                let fresh = try await client.state()
                if phase == .idle, state == nil { setState(fresh) }
            } catch {
                Logger.wave.error("Wave prepare state failed: \(WaveLog.describe(error), privacy: .public)")
                failed = true
            }
        }
        if !hasFreshMap {
            do {
                let fresh = try await client.map()
                hasFreshMap = true
                if map != fresh { map = fresh }
            } catch {
                Logger.wave.error("Wave prepare map failed: \(WaveLog.describe(error), privacy: .public)")
                failed = true
            }
        }
        prepareFailed = failed
    }

    /// «Повторить» после ошибки: продолжает с того же места.
    func retry() async {
        guard case .failed = phase else { return }
        await load(continuePlaying: true)
    }

    /// Сеть вернулась или приложение снова на экране. Волна в ошибке повторяет запрос с того же места,
    /// как «Повторить», но музыку сама не включает: волна, которая не играла, возвращается к «Включить
    /// волну» с курсом и очередью. До включения дотягивает то, что не успел prepare. Не чаще раза
    /// в recoveryInterval, чтобы не долбить сервер.
    func recover() async {
        guard client != nil else { return }
        let failed: Bool
        switch phase {
        case .failed: failed = true
        case .idle where prepareFailed: failed = false
        default: return
        }
        let time = now()
        if let lastRecovery, time.timeIntervalSince(lastRecovery) < recoveryInterval { return }
        lastRecovery = time
        if failed {
            await load(continuePlaying: true, mayStartPlaying: false)
        } else {
            await prepare()
        }
    }

    /// Чипы «Энергичнее / Спокойнее / Только моё / Незнакомое» и стрелки ↑↓ на iOS.
    func nudge(_ dir: WaveNudge) async {
        await perform { try await $0.nudge(dir) }
    }

    /// Отпускание точки на карте или клик по карте.
    func setCourse(x: Double, y: Double) async {
        await perform { try await $0.setCourse(x: x, y: y) }
        // Черновик держится до ответа, чтобы точка не прыгала назад; новый драг за это время не трогаем.
        if let draft = draftCourse, draft.x == x, draft.y == y { draftCourse = nil }
    }

    /// «Как обычно».
    func reset() async {
        await perform { try await $0.reset() }
    }

    /// Поле «Скажи словами». True, если сервер принял вопрос: тогда поле можно очистить,
    /// при ошибке текст остаётся, чтобы отправить ещё раз.
    @discardableResult
    func ask(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isAsking, !text.isEmpty else { return false }
        isAsking = true
        defer { isAsking = false }
        return await perform { try await $0.ask(text) }
    }

    /// Лайк/снятие лайка текущего (звезда Navidrome + событие). True, если и звезда, и событие прошли;
    /// ошибку модель показывает сама.
    @discardableResult
    func toggleLike() async -> Bool {
        guard let favorites, let trackId = currentTrackId else { return false }
        let wasLiked = favorites.isFavorite(itemType: .song, itemId: trackId)
        // Уведомление .cassetteFavoriteDidChange постит сам FavoritesService, посреди звезды.
        isTogglingLike = true
        let starError: Error?
        do {
            if wasLiked {
                try await favorites.unstar(itemType: .song, itemId: trackId)
            } else {
                try await favorites.star(itemType: .song, itemId: trackId)
            }
            starError = nil
        } catch {
            starError = error
        }
        isTogglingLike = false
        if knownLike?.id == trackId { knownLike = (trackId, favorites.isFavorite(itemType: .song, itemId: trackId)) }
        if let starError {
            Logger.wave.error("Wave like failed: \(WaveLog.describe(starError), privacy: .public)")
            toast?.showError(wasLiked ? "Не удалось убрать из любимого" : "Не удалось добавить в любимое")
            return false
        }
        likeRevision += 1
        let sent = enqueueEvent(wasLiked ? .unliked : .liked, trackId: trackId, isAction: true)
        return await sent?.value ?? false
    }

    /// «Не нравится»: трек уходит навсегда, играет следующий. True, если сервер принял событие.
    @discardableResult
    func dislike() async -> Bool {
        guard let trackId = currentTrackId else { return false }
        if isPlayingWave { dislikedId = trackId }
        let sent = enqueueEvent(.disliked, trackId: trackId, isAction: true)
        if isPlayingWave { await skip() }
        return await sent?.value ?? false
    }

    /// «Дальше». Событие skipped уходит через синхронизацию с плеером.
    func skip() async {
        guard let player, isPlayingWave else { return }
        do {
            try await player.skipToNext()
        } catch {
            Logger.wave.error("Wave skip failed: \(WaveLog.describe(error), privacy: .public)")
            toast?.showError("Не удалось переключить песню")
        }
    }

    // MARK: - Loading

    /// `mayStartPlaying` false (автоповтор): волну, которая не играет, не включает, только state и карта.
    private func load(continuePlaying: Bool, mayStartPlaying: Bool = true) async {
        guard let client else { return }
        phase = .loading
        epoch += 1
        let loadEpoch = epoch

        if map == nil { map = await client.cachedMap() }
        let mapTask = Task { try await client.map() }

        do {
            let fresh = try await client.state()
            // Ушли из волны, пока ждали: играть уже нечего, но и в loading не висим.
            guard loadEpoch == epoch else {
                if phase == .loading { phase = state == nil ? .idle : .ready }
                return
            }
            setState(fresh)
            prepareFailed = false
            if continuePlaying, isPlayingWave, playerIsOnWaveTrack {
                await syncTail()
                phase = .ready
            } else if mayStartPlaying {
                try await playWave(fresh)
                phase = .ready
            } else {
                // Включалась раньше в этой сессии — «Продолжить волну», иначе «Включить волну».
                phase = waveIds.isEmpty ? .idle : .ready
            }
        } catch {
            Logger.wave.error("Wave start failed: \(WaveLog.describe(error), privacy: .public)")
            if loadEpoch == epoch {
                fail(Self.message(for: error))
            } else if phase == .loading {
                phase = state == nil ? .idle : .ready
            }
        }

        // Карта вторична: её ошибка не мешает играть.
        do {
            let fresh = try await mapTask.value
            hasFreshMap = true
            if map != fresh { map = fresh }
        } catch {
            Logger.wave.error("Wave map refresh failed: \(WaveLog.describe(error), privacy: .public)")
        }
    }

    /// Ставит очередь волны в плеер и начинает queue[0].
    private func playWave(_ fresh: WaveState) async throws {
        guard let player, !fresh.queue.isEmpty else { throw WaveClientError.invalidResponse }
        let songs = fresh.queue.map(\.displayableSong)
        await player.setAutoExtendSuspended(true)
        waveIds.formUnion(songs.map(\.id))
        anchorId = songs[0].id
        isDrivingPlayer = true
        defer { isDrivingPlayer = false }
        do {
            try await player.play(tracks: songs, startIndex: 0)
        } catch {
            await player.setAutoExtendSuspended(false)
            throw error
        }
        isPlayingWave = true
        let ps = player.state
        updatePlaying(ps)
        lastTrackId = ps.currentTrack?.id
        lastIndex = ps.currentIndex
        lastPosition = ps.position
        lastDuration = ps.duration
        if let id = lastTrackId { rememberLike(of: id) }
        observePlayer()
        if let id = lastTrackId { enqueueEvent(.started, trackId: id, isAction: false) }
    }

    // MARK: - Requests

    private struct Ticket {
        let epoch: Int
        let action: Int
        let event: Int
        let isAction: Bool
    }

    /// Ответ ещё нужен: человек не ушёл из волны и не сделал нового действия; событие ещё и последнее.
    private func isCurrent(_ ticket: Ticket) -> Bool {
        ticket.epoch == epoch && ticket.action == actionSeq && (ticket.isAction || ticket.event == eventSeq)
    }

    /// True, если сервер ответил (даже если ответ уже перекрыт более новым действием).
    @discardableResult
    private func perform(_ request: (WaveClient) async throws -> WaveState) async -> Bool {
        guard let client else { return false }
        actionSeq += 1
        let ticket = Ticket(epoch: epoch, action: actionSeq, event: eventSeq, isAction: true)
        do {
            let fresh = try await request(client)
            guard isCurrent(ticket) else { return true }
            await apply(fresh)
            return true
        } catch {
            handle(error, ticket: ticket)
            return false
        }
    }

    /// Отдаёт задачу этого события: true, если сервер его принял.
    @discardableResult
    private func enqueueEvent(_ type: WaveEvent, trackId: String, isAction: Bool) -> Task<Bool, Never>? {
        guard let client else { return nil }
        if isAction { actionSeq += 1 } else { eventSeq += 1 }
        let ticket = Ticket(epoch: epoch, action: actionSeq, event: eventSeq, isAction: isAction)
        let previous = eventTask
        let task = Task { [weak self] () -> Bool in
            await previous?.value
            guard let self, ticket.epoch == self.epoch else { return false }
            do {
                let fresh = try await client.send(type, trackId: trackId)
                guard self.isCurrent(ticket) else { return true }
                await self.apply(fresh)
                return true
            } catch {
                self.handle(error, ticket: ticket)
                return false
            }
        }
        eventTask = Task { _ = await task.value }
        return task
    }

    private func setState(_ fresh: WaveState) {
        for track in fresh.queue { knownTracks[track.id] = track }
        state = fresh
    }

    private func apply(_ fresh: WaveState) async {
        setState(fresh)
        if phase != .ready, isPlayingWave { phase = .ready }
        await syncTail()
    }

    private func handle(_ error: Error, ticket: Ticket) {
        guard !(error is CancellationError), ticket.epoch == epoch else { return }
        Logger.wave.error("Wave request failed: \(WaveLog.describe(error), privacy: .public)")
        if case WaveClientError.unauthorized = error {
            fail(Self.authFailedMessage)
            return
        }
        if case WaveClientError.badRequest = error {
            toast?.showError("Волна не поняла запрос")
            return
        }
        guard state != nil else {
            fail(Self.message(for: error))
            return
        }
        // Фоновое событие без тоста: следующее обновит очередь.
        if ticket.isAction { toast?.showError(Self.unavailableMessage) }
    }

    /// Волна в ошибке. Пока ответа Navidrome нет, «Перемешать медиатеку» не предлагается.
    private func fail(_ message: String) {
        phase = .failed(message)
        canShuffleLibrary = false
        libraryProbeTask?.cancel()
        guard let libraryReachable else { return }
        libraryProbeTask = Task { [weak self] in
            let alive = await libraryReachable()
            guard let self, !Task.isCancelled, case .failed = self.phase else { return }
            self.canShuffleLibrary = alive
        }
    }

    nonisolated static func message(for error: Error) -> String {
        switch error {
        case WaveClientError.unauthorized: return authFailedMessage
        case is WaveClientError: return unavailableMessage
        default: return "Не удалось включить песню. Попробуй ещё раз."
        }
    }

    // MARK: - Player sync

    private var currentTrackId: String? {
        if isPlayingWave, let id = player?.state.currentTrack?.id { return id }
        return current?.id
    }

    private var playerIsOnWaveTrack: Bool {
        guard let id = player?.state.currentTrack?.id else { return false }
        return waveIds.contains(id)
    }

    /// play/skipToNext сначала двигают currentIndex и только после resolve ставят currentTrack:
    /// до этого queue[currentIndex] уже следующий, а currentTrack, позиция и длительность ещё старые.
    private static func isSettled(_ ps: PlayerState, on trackId: String) -> Bool {
        ps.currentTrack?.id == trackId && ps.queue.indices.contains(ps.currentIndex)
            && ps.queue[ps.currentIndex].id == trackId
    }

    private func rememberLike(of trackId: String) {
        knownLike = (trackId, favorites?.isFavorite(itemType: .song, itemId: trackId) ?? false)
    }

    /// Звезду поменяли где угодно (⌘L, полоса и полный плеер, CarPlay, сам toggleLike). Если это звезда
    /// играющего трека волны и не свой toggleLike, сервер узнаёт liked/unliked.
    private func favoritesDidChange() {
        likeRevision += 1
        guard !isTogglingLike, isPlayingWave, let favorites,
              let id = player?.state.currentTrack?.id, waveIds.contains(id)
        else { return }
        let liked = favorites.isFavorite(itemType: .song, itemId: id)
        defer { knownLike = (id, liked) }
        guard let known = knownLike, known.id == id, known.liked != liked else { return }
        enqueueEvent(liked ? .liked : .unliked, trackId: id, isAction: false)
    }

    /// Событий наружу у PlayerService нет: следим за его состоянием.
    private func observePlayer() {
        guard let player, isPlayingWave, !isObserving else { return }
        isObserving = true
        let ps = player.state
        withObservationTracking {
            _ = ps.currentTrack
            _ = ps.currentIndex
            _ = ps.queue
            _ = ps.position
            _ = ps.duration
            _ = ps.currentRadio
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isObserving = false
                self.playerStateDidChange()
                self.observePlayer()
            }
        }
    }

    /// Разбор смены состояния плеера. Идемпотентно: повторный вызов без изменений ничего не шлёт.
    func playerStateDidChange() {
        guard let player, isPlayingWave, !isDrivingPlayer else { return }
        let ps = player.state
        guard ps.currentRadio == nil,
              ps.queue.first?.id == anchorId,
              let track = ps.currentTrack,
              waveIds.contains(track.id)
        else {
            leaveWave()
            return
        }
        updatePlaying(ps)
        if track.id == lastTrackId {
            // Промежуток посреди смены трека: индекс уже новый, позиция и трек ещё старые. Сдвинуть тут
            // lastIndex значит потерять finished/skipped, когда сменится currentTrack.
            guard Self.isSettled(ps, on: track.id) else { return }
            lastPosition = ps.position
            if ps.duration > 0 { lastDuration = ps.duration }
            lastIndex = ps.currentIndex
            return
        }

        if let previous = lastTrackId, ps.currentIndex > lastIndex {
            if previous == dislikedId {
                dislikedId = nil
            } else {
                let natural = lastDuration > 0 && lastPosition >= lastDuration - Self.naturalEndTolerance
                enqueueEvent(natural ? .finished : .skipped, trackId: previous, isAction: false)
            }
        }
        lastTrackId = track.id
        lastIndex = ps.currentIndex
        lastPosition = ps.position
        lastDuration = ps.duration > 0 ? ps.duration : track.duration
        rememberLike(of: track.id)
        enqueueEvent(.started, trackId: track.id, isAction: false)
    }

    /// Экран за плеером: трек под currentIndex, а не currentTrack, который плеер ставит только после
    /// загрузки звука. Так нажатие «Дальше» или «Назад» меняет экран сразу.
    private func updatePlaying(_ ps: PlayerState) {
        guard ps.queue.indices.contains(ps.currentIndex) else { return }
        let song = ps.queue[ps.currentIndex]
        guard playing?.id != song.id else { return }
        playing = knownTracks[song.id] ?? WaveTrack(song: song)
    }

    /// Очередь плеера заменили не волной (альбом, плейлист, радио): дальше не наша.
    private func leaveWave() {
        Logger.wave.info("Wave left: player queue replaced")
        isPlayingWave = false
        playing = nil
        epoch += 1
        anchorId = nil
        lastTrackId = nil
        dislikedId = nil
        guard let player else { return }
        let previous = tailTask
        tailTask = Task {
            await previous?.value
            await player.setAutoExtendSuspended(false)
        }
    }

    /// Хвост очереди плеера после играющего трека = очередь волны после него. Играющий не трогаем.
    private func syncTail() async {
        let previous = tailTask
        let task = Task { [weak self] in
            await previous?.value
            await self?.replaceTail()
        }
        tailTask = task
        await task.value
    }

    private func replaceTail() async {
        guard let player, isPlayingWave, let queue = state?.queue else { return }
        let ps = player.state
        // Посреди смены трека хвост считался бы от старого: следующий задвоится. Доправит state на started.
        guard let playing = ps.currentTrack, Self.isSettled(ps, on: playing.id) else { return }
        let rest: ArraySlice<WaveTrack>
        if let index = queue.firstIndex(where: { $0.id == playing.id }) {
            rest = queue[(index + 1)...]
        } else {
            rest = queue[...]
        }
        let desired = rest.map(\.displayableSong)
        waveIds.formUnion(desired.map(\.id))

        let existing = ps.queue.dropFirst(ps.currentIndex + 1).map(\.id)
        let common = zip(existing, desired.map(\.id)).prefix { $0 == $1 }.count
        // С конца, перечитывая плеер: если трек сменился посреди правки, следующий state доправит.
        while isPlayingWave,
              Self.isSettled(player.state, on: playing.id),
              player.state.queue.count > player.state.currentIndex + 1 + common {
            await player.removeFromQueue(at: player.state.queue.count - 1)
        }
        guard isPlayingWave, Self.isSettled(player.state, on: playing.id), common < desired.count else { return }
        await player.appendToQueue(Array(desired[common...]))
    }
}

extension WaveTrack {
    /// Песня плеера как трек волны, когда её нет среди пришедших с сервера: без координат и «почему».
    init(song: DisplayableSong) {
        self.init(id: song.id, title: song.title, artist: song.artist ?? "", album: song.albumName ?? "",
                  albumId: song.albumId ?? "", coverArt: song.coverArtId ?? song.albumId ?? song.id, duration: Int(song.duration),
                  x: 0, y: 0, energySource: .audiomuse, isNew: false, why: "")
    }

    /// Трек волны как песня плеера; поля, которых нет в API, пустые.
    var displayableSong: DisplayableSong {
        DisplayableSong(
            id: id,
            title: title,
            artist: artist,
            albumId: albumId,
            albumName: album,
            artistId: nil,
            genre: nil,
            duration: TimeInterval(duration),
            trackNumber: nil,
            isDownloaded: false,
            coverArtId: coverArt ?? albumId,
            audioFormat: nil,
            replayGainTrackGain: nil,
            replayGainTrackPeak: nil,
            replayGainAlbumGain: nil,
            replayGainAlbumPeak: nil,
            replayGainBaseGain: nil,
            replayGainFallbackGain: nil
        )
    }
}
