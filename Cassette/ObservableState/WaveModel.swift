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
    /// Последние свои фразы, которые волна поняла: чипы «Недавно» под полем, свежая первой.
    private(set) var recentAsks: [String] = []
    /// True, когда текущее воспроизведение запущено волной (а не альбомом/плейлистом).
    private(set) var isPlayingWave = false
    /// prepare не дотянул state или свежую карту: сервер не ответил, recover() дотянет.
    private(set) var prepareFailed = false
    /// Волна в ошибке, а Navidrome отвечает: экран предлагает перемешать медиатеку.
    private(set) var canShuffleLibrary = false
    /// Подборка «Что включить?» (GET /picks): что показывает список на вкладке «Волна» iPhone.
    private(set) var picks: [WavePick] = []
    private(set) var picksPhase: Phase = .idle
    /// Подборка собрана в телефоне, потому что /picks не ответил; nil — подборка с сервера.
    private(set) var picksFallback: WavePicksFallback?
    /// Растёт с каждым новым списком: экран открывает его с первой строки.
    private(set) var picksRevision = 0
    @ObservationIgnored private var picksLoadedAt: Date?
    /// Вайбы библиотеки (GET /vibes) для ряда на «Что включить?» и листа «Вайб»; пусто — ряда нет.
    private(set) var vibes: [WaveVibe] = []
    private(set) var vibesFailed = false
    /// Вайб, который включается (ждём /vibe): его плитка показывает ожидание, повторный тап не шлёт второй.
    private(set) var pendingVibeId: String?
    /// Выбранный вайб волны: ждём ответа — тот, что включается, иначе из state.
    var currentVibeId: String? { pendingVibeId ?? state?.vibe?.id }
    /// Всё, из чего собрана подборка из телефона или медиатеки: из него очередь после тапа.
    @ObservationIgnored private var deviceSongs: [WaveDeviceSong] = []
    /// Серверы без волны (чужой Navidrome). Помнятся между запусками, чтобы экран не мигал.
    private var absentServers: Set<String> = []
    /// На активном сервере волны нет: подборка из медиатеки, обещаний волны на экранах нет.
    /// Временный сбой (сеть, 5xx, 401) сюда не попадает.
    var isAbsent: Bool { serverKey().map(absentServers.contains) ?? false }
    /// Последняя проверка, есть ли волна на сервере. Тесты ждут её.
    @ObservationIgnored private(set) var availabilityTask: Task<Void, Never>?
    /// Очередь, которую поставил `playFromLibrary`: повторное «Включить волну» ставит её на паузу.
    @ObservationIgnored private var libraryQueue: [String] = []
    /// С какого сервера показана подборка из медиатеки.
    @ObservationIgnored private var librarySongsServer: String?
    /// Вернулся через столько: подборка уже про другое время.
    nonisolated static let picksStaleAfter: TimeInterval = 30 * 60
    /// Где лежат id последней подборки сервера: без сервера её песни из телефона идут первыми.
    @ObservationIgnored private let picksStore: UserDefaults
    nonisolated static let lastPicksKey = "wave.lastPicks"
    nonisolated static let absentServersKey = "wave.absentServers"
    nonisolated static let recentAsksKey = "wave.recentAsks"
    nonisolated static let recentAsksLimit = 5

    /// Трек, на котором стоит плеер, пока волна у него. Меняется, как только плеер сдвинул индекс
    /// (до загрузки звука и до ответа сервера), поэтому экран меняется по нажатию и не откатывается.
    private(set) var playing: WaveTrack?

    /// Что играет: пока волна у плеера — его трек, иначе голова очереди сервера («Начнёт с»).
    var current: WaveTrack? { Self.current(queue: visibleQueue, playing: isPlayingWave ? playing : nil) }
    var upNext: [WaveTrack] { Self.upNext(queue: visibleQueue, after: current) }

    /// Очередь сервера без песен с «Не нравится»: шапка меняется по нажатию, не дожидаясь сервера.
    /// Экран фильтрует так же (WaveScreenData.queue).
    private var visibleQueue: [WaveTrack] {
        let queue = state?.queue ?? []
        let hidden = hiddenOrRepeatIds
        return hidden.isEmpty ? queue : queue.filter { !hidden.contains($0.id) }
    }

    /// «Не нравится», «Не в волну» и повторы: волна их не показывает и не ставит плееру.
    var hiddenOrRepeatIds: Set<String> { hiddenIds.union(repeatIds).union(waveHiddenIds) }

    /// Что заиграет следующим, пока волна играет: песня за играющей в очереди плеера (бывает и своя).
    var next: WaveTrack? {
        guard isPlayingWave, let ps = player?.state, ps.queue.indices.contains(ps.currentIndex + 1) else { return nil }
        let song = ps.queue[ps.currentIndex + 1]
        return knownTracks[song.id] ?? WaveTrack(song: song)
    }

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
        guard let id = current?.id else { return false }
        return isLiked(songId: id)
    }
    private var likeRevision = 0

    /// Звезда любой песни, с той же перерисовкой, что и isCurrentLiked (плеер, когда играет не волна).
    /// Пока звезда идёт до сервера — то, что человек нажал.
    func isLiked(songId: String) -> Bool {
        _ = likeRevision
        if let pendingLike, pendingLike.id == songId { return pendingLike.liked }
        return favorites?.isFavorite(itemType: .song, itemId: songId) ?? false
    }

    /// Сердце меняется в момент нажатия и держится, пока звезда идёт до сервера; ошибка его возвращает.
    struct PendingLike: Equatable {
        let id: String
        let liked: Bool
    }
    private(set) var pendingLike: PendingLike?

    /// Курс, который ждём от сервера после стрелки или «Как обычно»: плашка пишет его подпись сразу.
    struct PendingCourse: Equatable {
        let label: String
        let nudge: WaveNudge?
    }
    private(set) var pendingCourse: PendingCourse?
    nonisolated static let resetLabel = "как обычно"

    nonisolated static func label(_ dir: WaveNudge) -> String {
        switch dir {
        case .up: "энергичнее"
        case .down: "спокойнее"
        case .left: "только моё"
        case .right: "незнакомое"
        }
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
    /// Активный сервер; читается наблюдаемо, смену сервера видят и экраны.
    @ObservationIgnored private let serverKey: @MainActor () -> String?
    /// Любимое, недавнее и случайное с Navidrome для подборки без волны.
    @ObservationIgnored private let librarySongs: (@MainActor () async throws -> [WaveDeviceSong])?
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

    /// Песни, которые человек сам поставил в очередь посреди волны («Включить следующим», «Добавить
    /// в очередь»), в порядке добавления: стоят сразу за играющей, ответы сервера их не трогают.
    /// Заиграла или убрана — уходит из списка. Лист «Дальше» помечает их «Ты добавил».
    private(set) var userQueued: [String] = []
    /// Все свои песни этой волны: играет такая — волна не выключается, событий волне за неё нет.
    @ObservationIgnored private var userIds: Set<String> = []
    /// Волновые песни, которые человек убрал из «Дальше»: ответ сервера их не возвращает.
    @ObservationIgnored private var removedIds: Set<String> = []
    /// Очередь, за которой волна пошла сама: её песни только что звучали.
    @ObservationIgnored private var heardBefore: [DisplayableSong] = []
    /// Очередь плеера, какой волна видела её последней: разница с ней — правка человека.
    @ObservationIgnored private var seenQueue: [String] = []
    /// Волна сама правит хвост: промежуточные очереди не правки человека.
    @ObservationIgnored private var isEditingTail = false
    @ObservationIgnored nonisolated(unsafe) private var favoritesObserver: (any NSObjectProtocol)?

    /// Хвост цепочки событий /event (идут строго по очереди). Тесты ждут его.
    @ObservationIgnored private(set) var eventTask: Task<Void, Never>?
    /// Хвост цепочки правок очереди плеера.
    @ObservationIgnored private(set) var tailTask: Task<Void, Never>?
    /// Проверка Navidrome после ошибки волны. Тесты ждут её.
    @ObservationIgnored private(set) var libraryProbeTask: Task<Void, Never>?

    /// Окно «Вернуть» после «Не нравится»: отмены на сервере нет (docs/wave-api.md), поэтому событие
    /// disliked уходит только когда окно закрылось. В тестах короткое или бесконечное.
    @ObservationIgnored private let dislikeUndoWindow: Duration
    /// «Не нравится», которое ещё можно вернуть: где и с какого места играла песня.
    private struct PendingDislike {
        let trackId: String
        let index: Int?
        let position: TimeInterval
    }
    @ObservationIgnored private var pendingDislike: PendingDislike?
    /// Песни с «Не нравится» за сессию (и в окне «Вернуть»): волна их не показывает и не ставит,
    /// даже если ответ сервера ещё со старой очередью. «Вернуть» снимает.
    private(set) var hiddenIds: Set<String> = []
    /// Песни очереди сервера, уже звучавшие в этой волне под другим id: одна запись лежит в библиотеке
    /// дважды (Apple «Car-Man», Яндекс «Кар-Мэн»). Считается на каждый ответ сервера.
    private(set) var repeatIds: Set<String> = []
    /// Отсчёт окна «Вернуть». Тесты ждут его.
    @ObservationIgnored private(set) var dislikeTask: Task<Void, Never>?

    /// «Не в волну» за сессию: песни с двойниками и песни исполнителя, которые волна не показывает и не
    /// ставит, даже если ответ сервера ещё со старой очередью. «Вернуть» и ошибка сервера снимают.
    private(set) var waveHiddenIds: Set<String> = []
    /// Что скрыто и как вернуть: подборка до скрытия и песня, с которой ушли.
    private struct PendingHide {
        let ids: Set<String>
        let picks: [WavePick]
        let picksRevision: Int
        let skipped: PendingDislike?
        /// Запрос скрытия: true — сервер принял, и «Вернуть» снимает скрытие и там.
        let sent: Task<Bool, Never>?
    }
    @ObservationIgnored private var pendingHides: [WaveHideTarget: PendingHide] = [:]
    /// Скрытие или «Вернуть» после него целиком (пропуск, правка хвоста, ответ сервера).
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    /// Только шаги в плеере (хвост, пропуск, возврат): «Вернуть» ждёт их, а не ответа сервера.
    @ObservationIgnored private var hideLocalTask: Task<Void, Never>?
    /// Список «Не ставлю в волну» в Настройках (GET /hidden).
    private(set) var hiddenList: WaveHiddenList?
    private(set) var hiddenListPhase: Phase = .idle

    /// Без зависимостей (превью): методы ничего не делают.
    init() {
        client = nil
        player = nil
        favorites = nil
        toast = nil
        dislikeUndoWindow = .seconds(5)
        libraryReachable = nil
        serverKey = { nil }
        librarySongs = nil
        recoveryInterval = 0
        now = Date.init
        picksStore = .standard
    }

    init(
        client: WaveClient,
        playerService: any PlayerServiceProtocol,
        favoritesService: any FavoritesServiceProtocol,
        toastService: ToastService,
        dislikeUndoWindow: Duration = .seconds(5),
        libraryReachable: (@MainActor () async -> Bool)? = nil,
        serverKey: @escaping @MainActor () -> String? = { nil },
        librarySongs: (@MainActor () async throws -> [WaveDeviceSong])? = nil,
        recoveryInterval: TimeInterval = 10,
        now: @escaping () -> Date = Date.init,
        picksStore: UserDefaults = .standard
    ) {
        self.client = client
        self.player = playerService
        self.favorites = favoritesService
        self.toast = toastService
        self.dislikeUndoWindow = dislikeUndoWindow
        self.libraryReachable = libraryReachable
        self.serverKey = serverKey
        self.librarySongs = librarySongs
        self.recoveryInterval = recoveryInterval
        self.now = now
        self.picksStore = picksStore
        recentAsks = picksStore.stringArray(forKey: Self.recentAsksKey) ?? []
        absentServers = Set(picksStore.stringArray(forKey: Self.absentServersKey) ?? [])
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

    // MARK: - Есть ли волна на сервере

    /// Проверяет сервер при запуске и при каждой его смене. Звать, когда активный сервер уже известен.
    func watchServer(after last: String? = nil) {
        let key = serverKey()
        withObservationTracking { _ = serverKey() } onChange: { [weak self] in
            // Срабатывает внутри записи, до нового значения: читать на следующем ходу.
            Task { @MainActor [weak self] in self?.watchServer(after: key) }
        }
        guard key != last else { return }
        if last != nil { forgetWave() }
        player?.state.isWaveAvailable = !isAbsent
        if key != nil { checkAvailability() }
    }

    /// Признак ставит и снимает только ответ на /state: 404 на другом пути бывает у волны прежней версии.
    @discardableResult
    private func checkAvailability() -> Task<Void, Never> {
        let task = Task { _ = try? await fetchState() }
        availabilityTask = task
        return task
    }

    private func fetchState() async throws -> WaveState {
        guard let client else { throw WaveClientError.notConfigured }
        let key = serverKey()
        do {
            let fresh = try await client.state()
            if key == serverKey() { setAbsent(false, key) }
            return fresh
        } catch WaveClientError.absent {
            if key == serverKey() { setAbsent(true, key) }
            throw WaveClientError.absent
        }
    }

    private func setAbsent(_ absent: Bool, _ key: String?) {
        guard let key, absentServers.contains(key) != absent else { return }
        if absent { absentServers.insert(key) } else { absentServers.remove(key) }
        picksStore.set(absentServers.sorted(), forKey: Self.absentServersKey)
        player?.state.isWaveAvailable = !absent
        if absent { forgetWave() }
    }

    /// Курс, карта и вайбы другого сервера: показывать и играть их нельзя.
    private func forgetWave() {
        if isPlayingWave { leaveWave() }
        epoch += 1
        libraryProbeTask?.cancel()
        state = nil
        map = nil
        hasFreshMap = false
        vibes = []
        prepareFailed = false
        phase = .idle
    }

    // MARK: - Actions

    /// «Включить волну»: грузит карту и state, начинает играть queue[0] через PlayerService.
    /// `afterTurn`: волну включил поворот курса. queue[0] осталась от прошлого курса, новый начинается со следующей.
    func start(afterTurn: Bool = false) async {
        guard isAvailable, phase != .loading else { return }
        if phase == .ready, isPlayingWave { return }
        await load(continuePlaying: false, afterTurn: afterTurn)
    }

    /// Экран открыт до «Включить волну»: карта (сначала из кэша) и state, чтобы показать,
    /// с чего начнётся волна. Ничего не играет; если за это время нажали «Включить», state не трогает.
    /// Сервер не ответил: prepareFailed, и следующий вызов (recover, снова открытый экран) дотянет недостающее.
    func prepare() async {
        // Волну включили из меню песни раньше, чем открыли её экран: state у неё свой, карты ещё нет.
        let needsState = phase == .idle && state == nil
        guard let client, !isAbsent, phase == .idle || phase == .ready, !isPreparing, needsState || !hasFreshMap else { return }
        isPreparing = true
        defer { isPreparing = false }
        if map == nil { map = await client.cachedMap() }
        var failed = false
        if needsState {
            do {
                let fresh = try await fetchState()
                if phase == .idle, state == nil { setState(fresh) }
            } catch {
                if isAbsent { return }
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
        await recover(force: false)
    }

    /// Сохранён новый пароль сервера: волна в ошибке встаёт сразу, без паузы recoveryInterval.
    func credentialsChanged() async {
        await recover(force: true)
    }

    private func recover(force: Bool) async {
        guard client != nil else { return }
        let failed: Bool
        switch phase {
        case _ where isAbsent: failed = false
        case .failed: failed = true
        case .idle where prepareFailed, .ready where prepareFailed: failed = false
        default: return
        }
        let time = now()
        if !force, let lastRecovery, time.timeIntervalSince(lastRecovery) < recoveryInterval { return }
        lastRecovery = time
        if isAbsent {
            await checkAvailability().value
        } else if failed {
            await load(continuePlaying: true, mayStartPlaying: false)
        } else {
            await prepare()
        }
    }

    /// Чипы «Энергичнее / Спокойнее / Только моё / Незнакомое» и стрелки ↑↓ на iOS.
    /// True у всех поворотов курса: сервер его принял.
    @discardableResult
    func nudge(_ dir: WaveNudge) async -> Bool {
        // Та же стрелка ещё раз, пока ждём ответ, не уводит курс на второй шаг.
        guard pendingCourse?.nudge != dir else { return false }
        return await steer(PendingCourse(label: Self.label(dir), nudge: dir)) { try await $0.nudge(dir) }
    }

    /// Отпускание точки на карте или ползунка «Только моё · Незнакомое», клик по карте.
    @discardableResult
    func setCourse(x: Double, y: Double) async -> Bool {
        let before = state?.course
        let seq = actionSeq + 1
        let isAccepted = await perform { try await $0.setCourse(x: x, y: y) }
        if isAccepted, actionSeq == seq,
           let before, let course = state?.course,
           Self.isTurn(from: before, to: course) {
            offerCourseNow(since: before)
        }
        // Черновик держится до ответа, чтобы точка не прыгала назад; новый драг за это время не трогаем.
        if let draft = draftCourse, draft.x == x, draft.y == y { draftCourse = nil }
        return isAccepted
    }

    /// «Как обычно».
    @discardableResult
    func reset() async -> Bool {
        let pending = PendingCourse(label: Self.resetLabel, nudge: nil)
        guard pendingCourse != pending else { return false }
        return await steer(pending) { try await $0.reset() }
    }

    /// Сдвиг курса, после которого волна уже другая и предлагается «Включить сейчас»: два шага стрелки.
    nonisolated static let turnDistance = 0.3

    /// Допуск: 0,85 − 0,55 в Double чуть меньше 0,3.
    nonisolated static func isTurn(from old: WaveCourse, to new: WaveCourse) -> Bool {
        hypot(new.x - old.x, new.y - old.y) >= turnDistance - 1e-9
    }

    /// Ручка, которая ушла на сервер и ждёт ответа: ползунок стоит там, куда его поставили, а не прыгает назад.
    private(set) var pendingTune: WaveTune?

    /// Ползунок «Похожие на эту ↔ Разные»: очередь после играющего собирается заново.
    @discardableResult
    func setTune(_ tune: WaveTune) async -> Bool {
        guard tune != (pendingTune ?? state?.tune) else { return false }
        pendingTune = tune
        let isAccepted = await perform { try await $0.tune(tune) }
        if pendingTune == tune { pendingTune = nil }
        return isAccepted
    }

    /// Поворот курса с подписью сразу: держится до ответа (и до правки хвоста), новый поворот её сменяет.
    @discardableResult
    private func steer(_ pending: PendingCourse, alone: Bool = false,
                       _ request: @MainActor (WaveClient) async throws -> WaveState) async -> Bool {
        pendingCourse = pending
        let isAccepted = await perform(alone: alone, request)
        if pendingCourse == pending { pendingCourse = nil }
        return isAccepted
    }

    /// Поле «Скажи словами». True, если сервер принял вопрос: тогда поле можно очистить,
    /// при ошибке текст остаётся, чтобы отправить ещё раз.
    @discardableResult
    func ask(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isAsking, !text.isEmpty else { return false }
        isAsking = true
        defer { isAsking = false }
        // Прошлый ответ к новому вопросу не относится: при ошибке он выдавал бы себя за ответ на него.
        state?.answer = nil
        state?.answerTrackIds = []
        let before = state?.course
        let seq = actionSeq + 1
        guard await perform({ try await $0.ask(text) }) else { return false }
        // Ответ перекрыт новым действием: предлагать уже нечего.
        if actionSeq == seq {
            offerCourseNow(since: before)
            // Непонятая фраза курс не меняет (docs/wave-api.md): в «Недавно» ей делать нечего.
            if state?.course != before { rememberAsk(text) }
        }
        return true
    }

    private func rememberAsk(_ text: String) {
        let rest = recentAsks.filter { $0.localizedCaseInsensitiveCompare(text) != .orderedSame }
        recentAsks = Array(([text] + rest).prefix(Self.recentAsksLimit))
        picksStore.set(recentAsks, forKey: Self.recentAsksKey)
    }

    func forgetAsks() {
        recentAsks = []
        picksStore.removeObject(forKey: Self.recentAsksKey)
    }

    /// Курс повернули (словами, картой, ползунком), а песня играет: она доигрывает (запрос мог быть подстройкой), тост
    /// предлагает включить первую песню нового курса сейчас. «Не понял» (курс тот же) — без тоста.
    private func offerCourseNow(since before: WaveCourse?) {
        guard isPlayingWave, let before, let course = state?.course, course.x != before.x || course.y != before.y,
              let first = waveTail.first else { return }
        let title = WavePicksText.clean(first.title)
        toast?.show("Новый курс со следующей песни",
                    subtitle: first.artist.isEmpty ? title : "\(title) · \(first.artist)",
                    style: .info, duration: 6, coverArtId: first.coverId,
                    action: .playCourseNow(trackId: first.id))
    }

    /// «Включить сейчас» из тоста: первая песня нового курса играет сразу. Играющая уходит без skipped
    /// (это не пропуск), свои песни («Включить следующим») остаются сразу за новой.
    func playCourseNow(trackId: String) async {
        guard let player, isPlayingWave else { return }
        let tail = waveTail
        let ps = player.state
        // Песни уже нет в хвосте (волну включили заново, курс повернули ещё раз): предложение устарело.
        guard let target = tail.first(where: { $0.id == trackId }), ps.queue.indices.contains(ps.currentIndex) else {
            dismissCourseOffer()
            return
        }
        let upcoming = ps.queue.dropFirst(ps.currentIndex + 1)
        let mine = userQueued.compactMap { id in upcoming.first { $0.id == id } }
        let wave = [target] + tail.filter { $0.id != target.id }
        // Голова очереди та же: волна остаётся у плеера.
        let songs = Array(ps.queue[...ps.currentIndex]) + [target.displayableSong] + mine
            + wave.dropFirst().map(\.displayableSong)
        let index = ps.currentIndex + 1
        waveIds.formUnion(wave.map(\.id))
        isDrivingPlayer = true
        do {
            try await player.play(tracks: songs, startIndex: index)
        } catch {
            isDrivingPlayer = false
            Logger.wave.error("Wave play course now failed: \(WaveLog.describe(error), privacy: .public)")
            toast?.showError("Не удалось включить песню")
            return
        }
        isDrivingPlayer = false
        // Обогнали другой песней: play вернулся без ошибки, а очередь уже чужая.
        guard player.state.queue.first?.id == anchorId else {
            playerStateDidChange()
            return
        }
        let now = player.state
        seenQueue = now.queue.map(\.id)
        updatePlaying(now)
        lastTrackId = now.currentTrack?.id
        lastIndex = now.currentIndex
        lastPosition = now.position
        lastDuration = now.duration
        guard let id = lastTrackId else { return }
        rememberLike(of: id)
        enqueueEvent(.started, trackId: id, isAction: false)
        await syncTail()
    }

    /// Песни волны после играющей, как их ставит replaceTail: без своих, убранных и уже звучавших.
    private var waveTail: [WaveTrack] {
        guard let ps = player?.state else { return [] }
        let heard = Set(ps.queue.prefix(ps.currentIndex + 1).map(\.id))
        let mine = Set(userQueued)
        return Self.upNext(queue: visibleQueue, after: playing)
            .filter { !heard.contains($0.id) && !mine.contains($0.id) && !removedIds.contains($0.id) }
    }

    /// Лайк/снятие лайка текущего (звезда Navidrome + событие). True, если и звезда, и событие прошли;
    /// ошибку модель показывает сама.
    @discardableResult
    func toggleLike() async -> Bool {
        guard let trackId = currentTrackId, let wasLiked = await toggleStar(trackId) else { return false }
        let sent = enqueueEvent(wasLiked ? .unliked : .liked, trackId: trackId, isAction: true)
        return await sent?.value ?? false
    }

    /// Сердце в плеере, когда играет не волна: то же правило, что у toggleLike, без события волне.
    @discardableResult
    func toggleLike(songId: String) async -> Bool {
        await toggleStar(songId) != nil
    }

    /// Звезда песни. Сердце меняется сразу (pendingLike); повторное нажатие, пока звезда идёт до сервера,
    /// ничего не делает, а не снимает только что поставленное. Прежнее значение или nil, если не вышло
    /// (тост об ошибке показан).
    private func toggleStar(_ id: String) async -> Bool? {
        guard let favorites, pendingLike?.id != id else { return nil }
        let wasLiked = favorites.isFavorite(itemType: .song, itemId: id)
        pendingLike = PendingLike(id: id, liked: !wasLiked)
        // Уведомление .cassetteFavoriteDidChange постит сам FavoritesService, посреди звезды.
        isTogglingLike = true
        let starError: Error?
        do {
            if wasLiked {
                try await favorites.unstar(itemType: .song, itemId: id)
            } else {
                try await favorites.star(itemType: .song, itemId: id)
            }
            starError = nil
        } catch {
            starError = error
        }
        isTogglingLike = false
        if pendingLike?.id == id { pendingLike = nil }
        likeRevision += 1
        if knownLike?.id == id { knownLike = (id, favorites.isFavorite(itemType: .song, itemId: id)) }
        if let starError {
            Logger.wave.error("Wave like failed: \(WaveLog.describe(starError), privacy: .public)")
            toast?.showError(wasLiked ? "Не удалось убрать из любимого" : "Не удалось добавить в любимое")
            return nil
        }
        return wasLiked
    }

    /// «Не нравится»: сразу играет следующий, а внизу тост с «Вернуть». Событие (трек уходит навсегда,
    /// у владельца сервера и из библиотеки) уходит, когда окно «Вернуть» закрылось, раньше — по
    /// commitPendingDislike(). True, если было что отметить.
    @discardableResult
    func dislike() async -> Bool {
        // Повторный тап, пока экран ещё на той же песне: вторая отметка и второй пропуск не нужны.
        guard let trackId = currentTrackId, pendingDislike?.trackId != trackId else { return false }
        let track = knownTracks[trackId] ?? (current?.id == trackId ? current : nil)
        // Свою песню человек поставил сам: волне о ней не сообщаем, просто дальше.
        if isPlayingWave, userIds.contains(trackId) {
            let title = track.map { " «\(WaveText.splitTitle($0.title).main)»" } ?? ""
            toast?.show("Пропускаю\(title)", style: .info, duration: 2.5, coverArtId: track?.coverId)
            await skip()
            return true
        }
        // Второе «Не нравится» подряд: первое уходит сразу, окно открывается для второго.
        commitPendingDislike()
        hiddenIds.insert(trackId)
        let ps = player?.state
        pendingDislike = PendingDislike(trackId: trackId, index: isPlayingWave ? ps?.currentIndex : nil,
                                        position: ps?.position ?? 0)
        if isPlayingWave { dislikedId = trackId }
        let action = ToastAction.undoDislike(trackId: trackId)
        let title = track.map { "«\(WaveText.splitTitle($0.title).main)»" } ?? "эту песню"
        toast?.show("Больше не включу \(title)", style: .info, duration: Self.seconds(dislikeUndoWindow),
                    coverArtId: track?.coverId, action: action)
        let window = dislikeUndoWindow
        dislikeTask = Task { [weak self] in
            try? await Task.sleep(for: window)
            // VoiceOver на тосте: он не уходит, и «Вернуть» ещё можно нажать.
            while !Task.isCancelled, let toast = self?.toast, toast.isHeld, toast.current?.action == action {
                try? await Task.sleep(for: window)
            }
            guard !Task.isCancelled, self?.pendingDislike?.trackId == trackId else { return }
            self?.commitPendingDislike()
        }
        // Ошибка переключения не вытесняет тост с «Вернуть»: он важнее, и «Вернуть» работает без сети.
        if isPlayingWave { await skip(showsError: false) }
        return true
    }

    /// Отправляет отложенное «Не нравится» сейчас: окно закрылось, второе «Не нравится», ушли с экрана
    /// или из волны, приложение ушло в фон. Решение не теряется, тост с «Вернуть» убирается.
    /// Задача отправки, если было что отправить: уход в фон держит приложение живым до её конца.
    @discardableResult
    func commitPendingDislike() -> Task<Bool, Never>? {
        guard let pending = pendingDislike else { return nil }
        pendingDislike = nil
        dislikeTask?.cancel()
        toast?.dismiss(action: .undoDislike(trackId: pending.trackId))
        return enqueueEvent(.disliked, trackId: pending.trackId, isAction: true, evenAfterLeaving: true)
    }

    /// «Вернуть»: событие не уходит, песня остаётся в волне и снова играет с того же места. Без сети тоже.
    func undoDislike() async {
        guard let pending = pendingDislike else { return }
        pendingDislike = nil
        hiddenIds.remove(pending.trackId)
        dislikeTask?.cancel()
        toast?.show("Вернул", style: .success, duration: 2.5)
        guard isPlayingWave else { return }
        dislikedId = nil
        await returnTo(pending)
    }

    /// Снова играет песня, с которой ушли («Вернуть»): с того же места той же очереди.
    private func returnTo(_ pending: PendingDislike) async {
        guard let player, isPlayingWave else { return }
        let ps = player.state
        let index: Int? = if let i = pending.index, ps.queue.indices.contains(i), ps.queue[i].id == pending.trackId {
            i
        } else {
            ps.queue.lastIndex { $0.id == pending.trackId }
        }
        guard let index, ps.currentTrack?.id != pending.trackId || ps.currentIndex != index else { return }
        // Та же очередь с прежним индексом: голова та же, волна остаётся у плеера. Сменой трека правит
        // сама волна, поэтому за ушедший по ошибке трек skipped не уходит, started за вернувшийся — да.
        isDrivingPlayer = true
        do {
            try await player.play(tracks: ps.queue, startIndex: index)
            if pending.position > 0 { await player.seek(to: pending.position) }
        } catch {
            isDrivingPlayer = false
            Logger.wave.error("Wave return to track failed: \(WaveLog.describe(error), privacy: .public)")
            toast?.showError("Не удалось включить песню")
            return
        }
        isDrivingPlayer = false
        // Обогнали другой песней: play вернулся без ошибки, а очередь уже чужая.
        guard player.state.queue.first?.id == anchorId else {
            playerStateDidChange()
            return
        }
        let now = player.state
        updatePlaying(now)
        lastTrackId = now.currentTrack?.id
        lastIndex = now.currentIndex
        lastPosition = now.position
        lastDuration = now.duration
        guard let id = lastTrackId else { return }
        rememberLike(of: id)
        // Своя песня событий волне не шлёт.
        if !userIds.contains(id) { enqueueEvent(.started, trackId: id, isAction: false) }
        await syncTail()
    }

    nonisolated private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }

    /// «Дальше». Событие skipped уходит через синхронизацию с плеером.
    func skip() async {
        await skip(showsError: true)
    }

    private func skip(showsError: Bool) async {
        guard let player, isPlayingWave else { return }
        do {
            try await player.skipToNext()
        } catch {
            Logger.wave.error("Wave skip failed: \(WaveLog.describe(error), privacy: .public)")
            if showsError { toast?.showError("Не удалось переключить песню") }
        }
    }

    // MARK: - «Не в волну»

    /// Есть сервер волны: Настройки показывают раздел «Волна».
    var isAvailable: Bool { client != nil && !isAbsent }

    /// Свою песню («Ты добавил») из волны не убрать: волна её не ставила.
    func canHide(_ trackId: String) -> Bool {
        !(isPlayingWave && userIds.contains(trackId))
    }

    /// Меню «Не в волну» у ⊘: нет у своей песни. Читает `current`, поэтому экран перерисуется со сменой песни.
    var canHideCurrent: Bool {
        guard let id = current?.id else { return false }
        return canHide(id)
    }

    /// «Не в волну» из меню ⊘ или «Что включить?». Сразу: песня с двойниками (или исполнитель) пропадает из
    /// очереди и подборки, играющая пропускается как обычный пропуск, тост с «Вернуть». Событие уходит сразу;
    /// сервер не принял — всё возвращается с тостом об ошибке. Файл и звезда не трогаются.
    @discardableResult
    func hide(_ kind: WaveHideKind, track: WaveTrack) -> Task<Void, Never>? {
        guard client != nil, canHide(track.id) else { return nil }
        let target: WaveHideTarget = kind == .song ? .song(id: track.id) : .artist(name: WaveHideText.artistName(track.artist))
        let known = Array(knownTracks.values) + (state?.queue ?? []) + picks.map(\.track) + [track]
        let ids = Self.hideIds(kind, of: track, among: known)
        let shownId = currentTrackId
        let skips = isPlayingWave && shownId.map(ids.contains) == true
        let ps = player?.state
        let skipped = skips ? shownId.map { PendingDislike(trackId: $0, index: ps?.currentIndex, position: ps?.position ?? 0) } : nil
        let event: WaveEvent = kind == .song ? .hidden : .artistHidden
        let days = kind == .artistWeek ? WaveHideText.weekDays : nil
        let sent = enqueue(isAction: true, evenAfterLeaving: true, quiet: true) {
            try await $0.send(event, trackId: track.id, days: days)
        }
        pendingHides[target] = PendingHide(ids: ids, picks: picks, picksRevision: picksRevision, skipped: skipped, sent: sent)
        waveHiddenIds.formUnion(ids)
        picks.removeAll { ids.contains($0.id) }
        toast?.show(WaveHideText.toast(kind, track: track, now: now()), style: .info, duration: 5,
                    coverArtId: track.coverId, action: .undoWaveHide(target))
        let previousLocal = hideLocalTask
        let local = Task { [weak self] in
            await previousLocal?.value
            // Хвост без скрытого до пропуска: следующей не заиграет песня того же исполнителя.
            await self?.syncTail()
            if skips { await self?.skip(showsError: false) }
        }
        hideLocalTask = local
        let previous = hideTask
        let task = Task { [weak self] in
            await previous?.value
            await local.value
            guard let self else { return }
            // «Вернуть» уже сняло скрытие (restoreHide даст nil): откатывать нечего.
            guard await sent?.value == false, let pending = self.restoreHide(target) else { return }
            self.toast?.showError("Не удалось убрать из волны")
            if let skipped = pending.skipped { await self.returnTo(skipped) } else { await self.syncTail() }
        }
        hideTask = task
        return task
    }

    /// «Вернуть» в тосте: скрытие снимается на сервере, песни снова в очереди и подборке, ушедшая песня
    /// снова играет с того же места. Сервер не принял «Вернуть» — скрытие остаётся, тост об ошибке; не принял само
    /// скрытие — снимается только на клиенте.
    func undoHide(_ target: WaveHideTarget) async {
        guard let pending = restoreHide(target) else { return }
        toast?.show("Вернул в волну", style: .success, duration: 2.5)
        let previousLocal = hideLocalTask
        let local = Task { [weak self] in
            await previousLocal?.value
            guard let self else { return }
            if let skipped = pending.skipped { await self.returnTo(skipped) } else { await self.syncTail() }
        }
        hideLocalTask = local
        let previous = hideTask
        let task = Task { [weak self] in
            await previous?.value
            await local.value
            guard let self else { return }
            // Сервер скрытие не принял (нет сети): там снимать нечего, локальное уже снято.
            guard await pending.sent?.value == true else { return }
            let sent = self.enqueue(isAction: true, evenAfterLeaving: true, quiet: true) { try await $0.unhide(target) }
            guard await sent?.value == false else { return }
            self.pendingHides[target] = pending
            self.waveHiddenIds.formUnion(pending.ids)
            self.picks.removeAll { pending.ids.contains($0.id) }
            self.toast?.showError("Не удалось вернуть в волну")
            await self.syncTail()
            // Вернувшаяся песня снова скрыта: дальше, как после скрытия.
            if let id = self.currentTrackId, self.isPlayingWave, pending.ids.contains(id) {
                await self.skip(showsError: false)
            }
        }
        hideTask = task
        await task.value
    }

    /// Снимает скрытие на клиенте: ids, которых не держит другое скрытие, и подборка как была (если она та же).
    @discardableResult
    private func restoreHide(_ target: WaveHideTarget) -> PendingHide? {
        guard let pending = pendingHides.removeValue(forKey: target) else { return nil }
        waveHiddenIds = pendingHides.values.reduce(into: Set<String>()) { $0.formUnion($1.ids) }
        if picksRevision == pending.picksRevision {
            picks = pending.picks.filter { !waveHiddenIds.contains($0.id) }
        }
        toast?.dismiss(action: .undoWaveHide(target))
        return pending
    }

    /// Песни из `tracks`, которые уходят вместе с `track`: она и её двойники (SameSong) или все песни исполнителя.
    nonisolated static func hideIds(_ kind: WaveHideKind, of track: WaveTrack, among tracks: [WaveTrack]) -> Set<String> {
        var ids: Set<String> = [track.id]
        switch kind {
        case .song:
            for other in tracks where SameSong.isSame(other.sameSong, track.sameSong) { ids.insert(other.id) }
        case .artist, .artistWeek:
            let key = SameSong.artistKey(track.artist)
            for other in tracks where SameSong.artistKey(other.artist) == key { ids.insert(other.id) }
        }
        return ids
    }

    /// Список «Не ставлю в волну»: показанный остаётся, пока грузится новый.
    func loadHiddenList() async {
        guard let client, hiddenListPhase != .loading else { return }
        hiddenListPhase = .loading
        do {
            hiddenList = try await client.hidden()
            hiddenListPhase = .ready
        } catch is CancellationError {
            hiddenListPhase = hiddenList == nil ? .idle : .ready
        } catch {
            Logger.wave.error("Wave hidden list failed: \(WaveLog.describe(error), privacy: .public)")
            hiddenListPhase = .failed(Self.message(for: error))
        }
    }

    /// Свайп «Вернуть» в списке: строка уходит сразу, песни снова в волне. False — сервер не принял,
    /// строка вернулась.
    func unhide(_ target: WaveHideTarget) async -> Bool {
        guard let list = hiddenList else { return false }
        hiddenList = list.removing(target)
        let pending = restoreHide(target)
        let sent = enqueue(isAction: true, evenAfterLeaving: true, quiet: true) { try await $0.unhide(target) }
        guard await sent?.value == false else {
            if isPlayingWave { await syncTail() }
            return true
        }
        if let pending {
            pendingHides[target] = pending
            waveHiddenIds.formUnion(pending.ids)
        }
        if hiddenList == list.removing(target) { hiddenList = list }
        return false
    }

    // MARK: - Picks («Что включить?»)

    /// Подборка под час суток: любимое вперемешку с другим, разных вайбов; каждый вызов новая.
    /// Сервер не ответил: подборка с сервера на экране остаётся с тостом (если `keepsShown`), иначе
    /// собирается из `device` — того, что в телефоне. `isAutoRetry` (возврат на экран): показанная
    /// подборка из телефона остаётся в том же порядке, новый только по «Другие треки».
    func loadPicks(device: (@MainActor () async -> [WaveDeviceSong])? = nil, keepsShown: Bool = true,
                   isAutoRetry: Bool = false) async {
        guard let client, picksPhase != .loading else { return }
        picksPhase = .loading
        if isAbsent {
            await loadLibraryPicks(device: device, keepsShown: keepsShown, isAutoRetry: isAutoRetry)
            return
        }
        let hour = Calendar.current.component(.hour, from: now())
        do {
            let fresh = try await client.picks(hour: hour)
            for pick in fresh { knownTracks[pick.id] = pick.track }
            deviceSongs = []
            picksStore.set(fresh.map(\.id), forKey: Self.lastPicksKey)
            showPicks(fresh, fallback: nil)
        } catch is CancellationError {
            picksPhase = picks.isEmpty ? .idle : .ready
        } catch {
            Logger.wave.error("Wave picks failed: \(WaveLog.describe(error), privacy: .public)")
            if case WaveClientError.absent = error {
                await checkAvailability().value
                if isAbsent {
                    await loadLibraryPicks(device: device, keepsShown: keepsShown, isAutoRetry: isAutoRetry)
                    return
                }
            }
            let showsServerPicks = !picks.isEmpty && picksFallback == nil
            let fallback: WavePicksFallback = if case WaveClientError.unauthorized = error { .authFailed } else { .unreachable }
            if isAutoRetry, picksFallback != nil, !deviceSongs.isEmpty {
                picksFallback = fallback
                picksPhase = .ready
            } else if let device, !(showsServerPicks && keepsShown) {
                deviceSongs = await device()
                var rng = SystemRandomNumberGenerator()
                let last = picksStore.stringArray(forKey: Self.lastPicksKey) ?? []
                showPicks(WaveDevicePicks.picks(from: deviceSongs, preferring: last, using: &rng), fallback: fallback)
            } else {
                let message = Self.message(for: error)
                picksPhase = .failed(message)
                if !picks.isEmpty { toast?.showError(message) }
            }
        }
    }

    /// Подборка без волны: любимое, недавнее и случайное с Navidrome. Он не ответил — то, что в телефоне.
    private func loadLibraryPicks(device: (@MainActor () async -> [WaveDeviceSong])?, keepsShown: Bool,
                                  isAutoRetry: Bool) async {
        let key = serverKey()
        let isShown = picksFallback == .library && librarySongsServer == key && !picks.isEmpty
        if isAutoRetry, keepsShown, isShown {
            picksPhase = .ready
            return
        }
        do {
            deviceSongs = try await librarySongs?() ?? []
            librarySongsServer = key
            showPicks(Self.libraryPicks(from: deviceSongs), fallback: .library)
        } catch is CancellationError {
            picksPhase = picks.isEmpty ? .idle : .ready
        } catch {
            Logger.wave.error("Library picks failed: \(WaveLog.describe(error), privacy: .public)")
            if isShown, keepsShown {
                picksPhase = .ready
                toast?.showError("Сервер не ответил")
                return
            }
            deviceSongs = await device?() ?? []
            let fallback: WavePicksFallback = if case CassetteError.credentialsRejected = error { .authFailed } else { .unreachable }
            showPicks(Self.libraryPicks(from: deviceSongs), fallback: fallback)
        }
    }

    private static func libraryPicks(from songs: [WaveDeviceSong]) -> [WavePick] {
        var rng = SystemRandomNumberGenerator()
        return WaveDevicePicks.picks(from: songs, using: &rng)
    }

    /// Подборка для виджета: экран и `picks` не трогает, ошибка без тоста.
    func widgetPicks() async throws -> [WavePick] {
        guard let client else { return [] }
        if !isAbsent {
            do {
                return try await client.picks(hour: Calendar.current.component(.hour, from: now()))
            } catch WaveClientError.absent {
                await checkAvailability().value
                guard isAbsent else { throw WaveClientError.absent }
            }
        }
        return Self.libraryPicks(from: try await librarySongs?() ?? [])
    }

    /// Свежая подборка медиатеки без экрана (виджет, «Включить волну» снаружи): сначала `song`, если она есть.
    /// Медиатека не ответила: `song` играет одна. false: играть нечего.
    @discardableResult
    func playFromLibrary(startingWith song: DisplayableSong? = nil) async throws -> Bool {
        let songs: [WaveDeviceSong]
        do {
            songs = try await librarySongs?() ?? []
        } catch {
            guard song != nil else { throw error }
            songs = []
        }
        let shown = Self.libraryPicks(from: songs)
        guard let player, let start = song ?? shown.first?.track.displayableSong else { return false }
        if isPlayingWave { leaveWave() }
        var rng = SystemRandomNumberGenerator()
        let queue = WaveDevicePicks.queue(startingWith: start, then: shown.map(\.id), from: songs.map(\.song), using: &rng)
        try await player.play(tracks: queue, startIndex: 0)
        libraryQueue = queue.map(\.id)
        return true
    }

    /// «Включить волну» снаружи приложения: играющую ставит на паузу и снимает с неё, без волны на сервере
    /// включает подборку из медиатеки. Не вышло: ошибка со словами для человека.
    /// `onlyStarts`: просьба словами («Включи волну»), играющую на паузу не ставит.
    func toggleFromOutside(isOnline: Bool, onlyStarts: Bool = false) async throws {
        guard let player, serverKey() != nil else { throw WaveIntentError.noServer }
        if isPlayingWave || (!libraryQueue.isEmpty && player.state.queue.map(\.id) == libraryQueue) {
            if !onlyStarts {
                await player.togglePlayPause()
            } else if player.state.playbackState != .playing, player.state.playbackState != .loading {
                await player.resume()
            }
            return
        }
        if !isAbsent {
            await start()
            if case .failed(let message) = phase {
                switch message {
                case Self.authFailedMessage: throw WaveIntentError.password
                case Self.unavailableMessage: throw isOnline ? WaveIntentError.waveSilent : .offline
                default: throw WaveIntentError.failed
                }
            }
            guard isAbsent else { return }
        }
        let isStarted: Bool
        do {
            isStarted = try await playFromLibrary()
        } catch CassetteError.credentialsRejected {
            throw WaveIntentError.password
        } catch {
            Logger.wave.error("Library start failed: \(WaveLog.describe(error), privacy: .public)")
            throw isOnline ? WaveIntentError.serverSilent : .offline
        }
        guard isStarted else { throw WaveIntentError.emptyLibrary }
    }

    /// Подборка старше `picksStaleAfter`: при возврате в приложение нужна новая.
    var picksAreStale: Bool {
        guard let picksLoadedAt else { return false }
        return now().timeIntervalSince(picksLoadedAt) > Self.picksStaleAfter
    }

    private func showPicks(_ list: [WavePick], fallback: WavePicksFallback?) {
        picks = list
        picksFallback = fallback
        picksLoadedAt = now()
        picksRevision += 1
        picksPhase = .ready
    }

    /// Тап по песне подборки из телефона или медиатеки: играет она, дальше остальные из подборки, за ними
    /// остальное из того же места вперемешку.
    /// Без курса и /seed, волне ничего не шлётся: у /event нет времени события, позже его не отправить.
    /// Тап по уже играющей: не перезапускает, на паузе снимает с паузы.
    func playFromDevice(_ pick: WavePick) async {
        guard let player, let start = deviceSongs.first(where: { $0.song.id == pick.id }) else { return }
        if !isPlayingWave, player.state.currentTrack?.id == pick.id {
            if player.state.playbackState == .paused { await player.resume() }
            return
        }
        if isPlayingWave { leaveWave() }
        var rng = SystemRandomNumberGenerator()
        let shown = picksFallback == .library ? picks.map(\.id) : []
        let queue = WaveDevicePicks.queue(startingWith: start.song, then: shown, from: deviceSongs.map(\.song), using: &rng)
        do {
            try await player.play(tracks: queue, startIndex: 0)
        } catch {
            Logger.wave.error("Wave device pick play failed: \(WaveLog.describe(error), privacy: .public)")
            toast?.showError("Не удалось включить песню")
        }
    }

    /// Тап по треку подборки: он играет сразу, волна идёт от него (POST /seed), хвост доезжает следом.
    func play(pick: WavePick) async {
        guard client != nil else { return }
        if isAbsent {
            await playAlone(pick.track.displayableSong)
            return
        }
        guard await startWave(with: pick.track) else { return }
        // Подпись «от «…»» сразу, как у сервера: до ответа /seed висела бы подпись прошлого курса.
        await steer(PendingCourse(label: "от «\(pick.track.title)»", nudge: nil), alone: true) {
            try await $0.seed(trackId: pick.id)
        }
    }

    /// Песня играет сразу, как начало новой волны; хвост от /seed ставит зовущий. False: не заиграла или включили другое.
    /// `song`: песня зовущего целиком, с исполнителем и громкостью ReplayGain, которых в API волны нет.
    private func startWave(with track: WaveTrack, as song: DisplayableSong? = nil) async -> Bool {
        commitPendingDislike()
        epoch += 1
        hiddenIds.remove(track.id)
        knownTracks[track.id] = track
        do {
            try await playWave([track], first: song)
        } catch is CancellationError {
            return false
        } catch {
            Logger.wave.error("Wave pick play failed: \(WaveLog.describe(error), privacy: .public)")
            toast?.showError("Не удалось включить песню")
            return false
        }
        phase = .ready
        return true
    }

    /// Чем кончилась «Волна от …».
    enum SongWave {
        /// Волна пошла, или её обогнало другое действие: зовущему делать нечего.
        case handled
        /// Волна не ответила или не знает песню; песня уже включена, хвост собирает зовущий.
        case songAlone
        /// Волны на сервере нет, ничего не включено.
        case noWave
    }

    /// «Волна от песни / альбома / исполнителя» (SIM-02).
    func playWave(from song: DisplayableSong) async -> SongWave {
        guard let client, !isAbsent else { return .noWave }
        guard await startWave(with: knownTracks[song.id] ?? WaveTrack(song: song), as: song) else { return .handled }
        let pending = PendingCourse(label: "от «\(song.title)»", nudge: nil)
        pendingCourse = pending
        defer { if pendingCourse == pending { pendingCourse = nil } }
        actionSeq += 1
        let ticket = Ticket(epoch: epoch, action: actionSeq, event: eventSeq, isAction: true)
        do {
            let fresh = try await client.seed(trackId: song.id)
            if isCurrent(ticket) { await apply(fresh) }
            return .handled
        } catch {
            guard isCurrent(ticket) else { return .handled }
            Logger.wave.error("Wave from song failed: \(WaveLog.describe(error), privacy: .public)")
            if case WaveClientError.absent = error { checkAvailability() }
            leaveWave()
            phase = .idle
            return .songAlone
        }
    }

    /// Волны на сервере нет: песня просто играет.
    private func playAlone(_ song: DisplayableSong) async {
        do {
            try await player?.play(tracks: [song], startIndex: 0)
        } catch {
            Logger.wave.error("Song play without wave failed: \(WaveLog.describe(error), privacy: .public)")
            toast?.showError("Не удалось включить песню")
        }
    }

    /// Вайбы заново: после дизлайков заглушённый стиль пропадает. Ошибка не мешает подборке: ряд остаётся прежним.
    func loadVibes() async {
        guard let client, !isAbsent else { return }
        do {
            vibes = try await client.vibes().vibes
            vibesFailed = false
        } catch {
            vibesFailed = true
            Logger.wave.error("Wave vibes failed: \(WaveLog.describe(error), privacy: .public)")
        }
    }

    /// Тап по вайбу: волна уходит в него (POST /vibe), его первый трек играет сразу, дальше только этот вайб.
    func play(vibe: WaveVibe) async {
        guard let client, pendingVibeId == nil else { return }
        commitPendingDislike()
        epoch += 1
        let startEpoch = epoch
        pendingVibeId = vibe.id
        pendingCourse = PendingCourse(label: vibe.title, nudge: nil)
        defer {
            pendingVibeId = nil
            if pendingCourse?.label == vibe.title { pendingCourse = nil }
        }
        do {
            let fresh = try await client.vibe(id: vibe.id)
            guard startEpoch == epoch else { return }   // за это время включили другое
            setState(fresh)
            try await playWave(fresh.queue.filter { !hiddenOrRepeatIds.contains($0.id) })
            phase = .ready
        } catch is CancellationError {
            return
        } catch {
            Logger.wave.error("Wave vibe failed: \(WaveLog.describe(error), privacy: .public)")
            if startEpoch == epoch { toast?.showError("Не удалось включить «\(vibe.title)»") }
        }
    }

    /// Очередь кончилась (MEX-02): волна идёт дальше от её последней песни. Плеер молчит в `.loading` и ждёт
    /// ответа; пауза, другая песня или добавленная в очередь за это время значат, что волна уже не нужна.
    func continueAfterQueue(from song: DisplayableSong) async -> WaveAfterQueue {
        guard let client, let player, !isPlayingWave, !isAbsent else { return .unavailable }
        let ended = player.state.queue
        let index = player.state.currentIndex
        commitPendingDislike()
        epoch += 1
        let startEpoch = epoch
        do {
            let (song, fresh) = try await seedAfterQueue([song] + ended.prefix(max(index, 0)).reversed().prefix(2), client: client)
            let now = player.state
            guard now.playbackState == .loading, !now.isLiveStream, now.currentIndex == index,
                  now.queue.map(\.id) == ended.map(\.id)
            else { return .overtaken }
            guard startEpoch == epoch else { return .unavailable }   // волну включают иначе, её запрос ещё в пути
            // Альбом только что звучал: волна от него не должна начаться с него же. В маленькой библиотеке
            // другого может не быть, тогда не повторяется только последняя песня.
            var queue: [WaveTrack] = []
            for heard in [ended, [song]] where queue.isEmpty {
                heardBefore = heard
                setState(fresh)
                queue = fresh.queue.filter { !hiddenOrRepeatIds.contains($0.id) }
            }
            try await playWave(queue, after: heardBefore)
            phase = .ready
            toast?.showConfirmation("Волна от «\(song.title)»", coverArtId: song.coverArtId)
            return .started
        } catch is CancellationError {
            if !isPlayingWave { heardBefore = [] }
            return .overtaken
        } catch {
            Logger.wave.error("Wave after queue failed: \(WaveLog.describe(error), privacy: .public)")
            if !isPlayingWave { heardBefore = [] }
            let isWaiting = player.state.playbackState == .loading && startEpoch == epoch
            switch error as? WaveClientError {
            case .notConfigured: break
            case .absent: checkAvailability()
            case .badRequest: if isWaiting { toast?.show("Волна пока не знает эту песню", style: .info) }
            case .some: if isWaiting { toast?.showError("Волна не отвечает") }
            case nil: toast?.showError("Не удалось включить песню")
            }
            return .unavailable
        }
    }

    /// Только что скачанную песню волна ещё не знает: тогда она идёт от той, что звучала перед ней.
    private func seedAfterQueue(_ songs: [DisplayableSong], client: WaveClient) async throws -> (DisplayableSong, WaveState) {
        for song in songs.dropLast() {
            do {
                return (song, try await client.seed(trackId: song.id))
            } catch WaveClientError.badRequest {}
        }
        guard let last = songs.last else { throw WaveClientError.invalidResponse }
        return (last, try await client.seed(trackId: last.id))
    }

    // MARK: - Loading

    /// `mayStartPlaying` false (автоповтор): волну, которая не играет, не включает, только state и карта.
    private func load(continuePlaying: Bool, mayStartPlaying: Bool = true, afterTurn: Bool = false) async {
        guard let client else { return }
        // «Не нравится» в окне «Вернуть», пока волна не играла: решение уходит до того, как волна заиграет.
        commitPendingDislike()
        phase = .loading
        epoch += 1
        let loadEpoch = epoch
        let head = player?.state.queue.first?.id

        if map == nil { map = await client.cachedMap() }
        let mapTask = Task { try await client.map() }

        do {
            let fresh = try await fetchState()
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
                // Пока ждали сервер, включили альбом: он и играет. Очередь, поднятая с прошлого запуска, стоит на паузе.
                if !isPlayingWave, let ps = player?.state, ps.queue.first?.id != head,
                   ps.playbackState == .playing || ps.playbackState == .loading { throw CancellationError() }
                let queue = fresh.queue.filter { !hiddenOrRepeatIds.contains($0.id) }
                let turned = queue.filter { $0.id != fresh.queue.first?.id }
                try await playWave(afterTurn && !turned.isEmpty ? turned : queue)
                phase = .ready
            } else {
                // Включалась раньше в этой сессии — «Продолжить волну», иначе «Включить волну».
                phase = waveIds.isEmpty ? .idle : .ready
            }
        } catch is CancellationError {
            // Включили другое: волна ждёт следующего нажатия, это не сбой.
            if loadEpoch == epoch || phase == .loading { phase = state == nil ? .idle : .ready }
        } catch where isAbsent {
            // Волны на сервере нет: экран уже показывает, что работает без неё.
            mapTask.cancel()
            phase = .idle
            return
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

    /// Ставит очередь волны в плеер и начинает queue[0]. `after`: очередь, за которой волна пошла сама;
    /// `first`: queue[0] со всеми полями, когда они известны.
    private func playWave(_ queue: [WaveTrack], after ended: [DisplayableSong] = [],
                          first: DisplayableSong? = nil) async throws {
        guard let player, !queue.isEmpty else { throw WaveClientError.invalidResponse }
        var songs = queue.map(\.displayableSong)
        if let first { songs[0] = first }
        heardBefore = ended
        let startEpoch = epoch
        await player.setWavePlaying(true)
        waveIds.formUnion(songs.map(\.id))
        anchorId = songs[0].id
        forgetUserQueue()
        dismissCourseOffer()
        isDrivingPlayer = true
        defer { isDrivingPlayer = false }
        do {
            try await player.play(tracks: songs, startIndex: 0)
        } catch {
            // Волну уже включают иначе: признак теперь её.
            if startEpoch == epoch { await player.setWavePlaying(false) }
            throw error
        }
        // Пока волна вставала в плеер, включили другое: обогнанный play возвращается без ошибки.
        guard player.state.queue.first?.id == songs[0].id else {
            if startEpoch == epoch {
                if isPlayingWave {
                    leaveWave()
                } else {
                    anchorId = nil
                    await player.setWavePlaying(false)
                }
            }
            throw CancellationError()
        }
        // Повтор из альбома гонял бы волну по кругу, а выключить его в листе волны нечем.
        await player.setRepeatMode(.off)
        // Песня, добавленная, пока волна вставала в плеер, своя: иначе хвост волны её вытеснит.
        seenQueue = songs.map(\.id)
        let ps = player.state
        let edited = noteQueueEdits(ps)
        isPlayingWave = true
        updatePlaying(ps)
        lastTrackId = ps.currentTrack?.id
        lastIndex = ps.currentIndex
        lastPosition = ps.position
        lastDuration = ps.duration
        if let id = lastTrackId { rememberLike(of: id) }
        observePlayer()
        if edited { scheduleTailSync() }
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
    /// `alone`: волны ещё нет и сервер не ответил, тогда песня доигрывает одна, без экрана ошибки.
    @discardableResult
    private func perform(alone: Bool = false, _ request: @MainActor (WaveClient) async throws -> WaveState) async -> Bool {
        guard let client else { return false }
        actionSeq += 1
        let ticket = Ticket(epoch: epoch, action: actionSeq, event: eventSeq, isAction: true)
        do {
            let fresh = try await request(client)
            guard isCurrent(ticket) else { return true }
            await apply(fresh)
            return true
        } catch {
            handle(error, ticket: ticket, alone: alone)
            return false
        }
    }

    /// Отдаёт задачу этого события: true, если сервер его принял.
    /// `evenAfterLeaving`: событие уходит, даже если до его очереди из волны ушли (отложенное «Не нравится»).
    @discardableResult
    private func enqueueEvent(_ type: WaveEvent, trackId: String, isAction: Bool,
                              evenAfterLeaving: Bool = false) -> Task<Bool, Never>? {
        enqueue(isAction: isAction, evenAfterLeaving: evenAfterLeaving) { try await $0.send(type, trackId: trackId) }
    }

    /// Запрос в цепочку событий. `quiet`: ошибку разбирает зовущий (откат «Не в волну»), волна не уходит в ошибку.
    private func enqueue(isAction: Bool, evenAfterLeaving: Bool = false, quiet: Bool = false,
                         _ request: @escaping @MainActor (WaveClient) async throws -> WaveState) -> Task<Bool, Never>? {
        guard let client else { return nil }
        if isAction { actionSeq += 1 } else { eventSeq += 1 }
        let ticket = Ticket(epoch: epoch, action: actionSeq, event: eventSeq, isAction: isAction)
        let previous = eventTask
        let task = Task { [weak self] () -> Bool in
            await previous?.value
            guard let self, evenAfterLeaving || ticket.epoch == self.epoch else { return false }
            do {
                let fresh = try await request(client)
                guard self.isCurrent(ticket) else { return true }
                await self.apply(fresh)
                return true
            } catch {
                if quiet {
                    Logger.wave.error("Wave request failed: \(WaveLog.describe(error), privacy: .public)")
                } else {
                    self.handle(error, ticket: ticket)
                }
                return false
            }
        }
        eventTask = Task { _ = await task.value }
        return task
    }

    private func setState(_ fresh: WaveState) {
        for track in fresh.queue { knownTracks[track.id] = track }
        var heard: [DisplayableSong] = []
        if isPlayingWave, let ps = player?.state, ps.queue.indices.contains(ps.currentIndex) {
            heard = Array(ps.queue[...ps.currentIndex])
        }
        // Звучавшее до волны повтор и под тем же id; звучавшее в самой волне нет: там и играющая.
        let before = Set(heardBefore.map(\.id)).subtracting(heard.map(\.id))
        repeatIds = Self.repeatIds(queue: fresh.queue, heard: heardBefore + heard)
            .union(fresh.queue.map(\.id).filter(before.contains))
        state = fresh
    }

    /// Песни очереди, повторяющие уже сыгранную в волне или стоящую выше (SameSong).
    nonisolated static func repeatIds(queue: [WaveTrack], heard: [DisplayableSong]) -> Set<String> {
        SameSong.repeatedIds(in: queue.map(\.sameSong), after: heard.map(\.sameSong))
    }

    private func apply(_ fresh: WaveState) async {
        setState(fresh)
        if phase != .ready, isPlayingWave { phase = .ready }
        await syncTail()
    }

    private func handle(_ error: Error, ticket: Ticket, alone: Bool = false) {
        guard !(error is CancellationError), ticket.epoch == epoch else { return }
        Logger.wave.error("Wave request failed: \(WaveLog.describe(error), privacy: .public)")
        if case WaveClientError.unauthorized = error {
            fail(Self.authFailedMessage)
            return
        }
        if case WaveClientError.absent = error {
            checkAvailability()
            if state == nil {
                if isPlayingWave { leaveWave() }
                phase = .idle
                return
            }
        }
        if alone, state == nil {
            leaveWave()
            phase = .idle
            toast?.show("Волна не ответила · играет одна песня", style: .info)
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

    /// Песня, которую видит экран: пока волна играет — под индексом плеера (`playing`), а не currentTrack,
    /// который после «Дальше» ещё старый до загрузки звука.
    private var currentTrackId: String? {
        if isPlayingWave, let id = playing?.id ?? player?.state.currentTrack?.id { return id }
        return current?.id
    }

    /// Плеер на песне этой волны, волновой или своей: «Повторить» её не обрывает.
    private var playerIsOnWaveTrack: Bool {
        guard let id = player?.state.currentTrack?.id else { return false }
        return waveIds.contains(id) || userIds.contains(id)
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
        guard ps.currentRadio == nil, ps.queue.first?.id == anchorId else {
            leaveWave()
            return
        }
        // Свою песню замечаем до проверки трека: её могли успеть включить.
        let edited = noteQueueEdits(ps)
        guard let track = ps.currentTrack, waveIds.contains(track.id) || userIds.contains(track.id) else {
            leaveWave()
            return
        }
        if edited { scheduleTailSync() }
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
            } else if !userIds.contains(previous) {
                let natural = lastDuration > 0 && lastPosition >= lastDuration - Self.naturalEndTolerance
                enqueueEvent(natural ? .finished : .skipped, trackId: previous, isAction: false)
            }
        }
        lastTrackId = track.id
        lastIndex = ps.currentIndex
        lastPosition = ps.position
        lastDuration = ps.duration > 0 ? ps.duration : track.duration
        rememberLike(of: track.id)
        dismissCourseOffer()
        // Своя песня волне не started и не пропуск волновой: волна узнает следующую свою.
        if userIds.contains(track.id) {
            if let index = userQueued.firstIndex(of: track.id) { userQueued.remove(at: index) }
        } else {
            enqueueEvent(.started, trackId: track.id, isAction: false)
        }
    }

    /// Человек сам поправил очередь плеера посреди волны. Добавленное — свои песни, убранные волновые
    /// не возвращаются, перестановка своих задаёт их новый порядок. True, если очередь менялась.
    private func noteQueueEdits(_ ps: PlayerState) -> Bool {
        let ids = ps.queue.map(\.id)
        guard !isEditingTail, ids != seenQueue else { return false }
        let changes = ids.difference(from: seenQueue).inferringMoves()
        seenQueue = ids
        var moved = false
        for change in changes {
            switch change {
            case let .insert(_, id, associatedWith: nil):
                // Место своей песни берётся из очереди: «следующей» встаёт перед прежними своими.
                userQueued.append(id)
                userIds.insert(id)
                moved = true
            case let .remove(_, id, associatedWith: nil):
                if let index = userQueued.firstIndex(of: id) {
                    userQueued.remove(at: index)
                } else {
                    removedIds.insert(id)
                }
            case .insert:
                moved = true
            case .remove:
                break
            }
        }
        if moved {
            var left = userQueued
            userQueued = ids.dropFirst(ps.currentIndex + 1).filter { id in
                guard let index = left.firstIndex(of: id) else { return false }
                left.remove(at: index)
                return true
            }
        }
        return true
    }

    /// Песня сменилась или волна ушла: «Включить сейчас» уже не про то, что играет.
    private func dismissCourseOffer() {
        if case .playCourseNow = toast?.current?.action { toast?.dismiss() }
    }

    private func forgetUserQueue() {
        userQueued = []
        userIds = []
        removedIds = []
        seenQueue = []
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
        commitPendingDislike()
        isPlayingWave = false
        playing = nil
        epoch += 1
        anchorId = nil
        lastTrackId = nil
        dislikedId = nil
        heardBefore = []
        forgetUserQueue()
        dismissCourseOffer()
        guard let player else { return }
        let previous = tailTask
        tailTask = Task {
            await previous?.value
            await player.setWavePlaying(false)
        }
    }

    /// Хвост очереди плеера после играющего трека = свои песни человека, потом очередь волны после него.
    /// Играющий не трогаем.
    private func syncTail() async {
        await scheduleTailSync().value
    }

    /// Правка хвоста в очередь за прежними: tailTask сразу её включает.
    @discardableResult
    private func scheduleTailSync() -> Task<Void, Never> {
        let previous = tailTask
        let task = Task { [weak self] in
            await previous?.value
            await self?.replaceTail()
        }
        tailTask = task
        return task
    }

    private func replaceTail() async {
        guard let player, isPlayingWave, let queue = state?.queue.filter({ !hiddenOrRepeatIds.contains($0.id) }) else { return }
        let ps = player.state
        // Посреди смены трека хвост считался бы от старого: следующий задвоится. Доправит state на started.
        guard let playing = ps.currentTrack, Self.isSettled(ps, on: playing.id) else { return }
        let rest: ArraySlice<WaveTrack>
        if let index = queue.firstIndex(where: { $0.id == playing.id }) {
            rest = queue[(index + 1)...]
        } else {
            rest = queue[...]
        }
        _ = noteQueueEdits(ps)
        isEditingTail = true
        // Очередь, какой её оставляет правка. Человек мог добавить песню, пока правка ждала плеер: она
        // видна разницей фактической очереди с ожидаемой и становится своей, а не срезается следующей правкой.
        var expected = ps.queue.map(\.id)
        defer {
            isEditingTail = false
            if isPlayingWave {
                seenQueue = expected
                if noteQueueEdits(player.state) { scheduleTailSync() }
            }
        }
        // Свои песни сразу за играющей в порядке добавления; сыгранные и убранные из списка уходят.
        let tail = Array(ps.queue.dropFirst(ps.currentIndex + 1))
        var unclaimed = tail
        let mine = userQueued.compactMap { id -> DisplayableSong? in
            guard let index = unclaimed.firstIndex(where: { $0.id == id }) else { return nil }
            return unclaimed.remove(at: index)
        }
        userQueued = mine.map(\.id)
        let mineIds = Set(userQueued)
        let wave = rest.filter { !mineIds.contains($0.id) && !removedIds.contains($0.id) }.map(\.displayableSong)
        waveIds.formUnion(wave.map(\.id))
        let desired = mine + wave

        let existing = tail.map(\.id)
        let common = zip(existing, desired.map(\.id)).prefix { $0 == $1 }.count
        // С конца, перечитывая плеер: если трек сменился посреди правки, следующий state доправит.
        // Очередь разошлась с ожидаемой (правка человека посреди): дальше не режем, доправит повторная правка.
        while isPlayingWave,
              Self.isSettled(player.state, on: playing.id),
              player.state.queue.map(\.id) == expected,
              expected.count > player.state.currentIndex + 1 + common {
            await player.removeFromQueue(at: expected.count - 1)
            expected.removeLast()
        }
        guard isPlayingWave, Self.isSettled(player.state, on: playing.id), player.state.queue.map(\.id) == expected,
              common < desired.count else { return }
        let added = Array(desired[common...])
        await player.appendToQueue(added)
        expected += added.map(\.id)
    }
}

extension WaveTrack {
    /// Песня плеера как трек волны, когда её нет среди пришедших с сервера: без координат и «почему».
    nonisolated init(song: DisplayableSong) {
        self.init(id: song.id, title: song.title, artist: song.artist ?? "", album: song.albumName ?? "",
                  albumId: song.albumId ?? "", coverArt: song.coverArtId ?? song.albumId ?? song.id, duration: Int(song.duration),
                  x: 0, y: 0, energySource: .audiomuse, isNew: false, why: "", artistId: song.artistId, songGenre: song.genre)
    }

    /// Трек волны как песня плеера; поля, которых нет в API, пустые.
    var displayableSong: DisplayableSong {
        DisplayableSong(
            id: id,
            title: title,
            artist: artist,
            albumId: albumId,
            albumName: album,
            artistId: artistId,
            genre: songGenre,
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
