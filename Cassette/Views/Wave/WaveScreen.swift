import SwiftUI

/// Полный экран волны на Mac и iPad, открывается из капсулы плеера: сейчас играет и карта-пульт
/// двумя колонками. На iPhone та же колонка «сейчас играет» в PhonePlayerView.
/// Читает и зовёт только WaveModel; транспорт (назад, пауза, перемотка) идёт в PlayerService.
struct WaveScreen: View {
    @Environment(\.appContainer) private var container

    var body: some View {
        if let container {
            WaveScreenWired(container: container, model: container.waveModel)
        } else {
            WaveRoomBackground(palette: .neutral)
        }
    }
}

extension EnvironmentValues {
    /// Mac: «Назад» по Esc с полного экрана волны; nil — Esc занят поиском или полным плеером.
    @Entry var waveEscape: (() -> Void)?
}

/// Сборка WaveScreenData и WaveActions из модели. Отдельно от раскладки, чтобы превью
/// и снимки кормили раскладку фикстурами.
struct WaveWiring {
    let container: AppContainer
    let model: WaveModel
    var toasts: ToastService?
    /// «Что включить?»: курс, ручки и «Скажи словами» включают волну, если она ещё не играла.
    var startsOnSteer = false

    var data: WaveScreenData {
        WaveScreenData(
            phase: model.phase, map: model.map, state: model.state, isAsking: model.isAsking,
            draft: model.draftCourse.map { WavePoint(x: $0.x, y: $0.y) },
            isPlayingWave: model.isPlayingWave, likedCurrent: model.isCurrentLiked, playing: model.playing,
            pendingCourse: model.pendingCourse?.label, next: model.next,
            prepareFailed: model.prepareFailed, canShuffleLibrary: model.canShuffleLibrary,
            hiddenIds: model.hiddenOrRepeatIds, canHideCurrent: model.canHideCurrent, pendingTune: model.pendingTune,
            recentAsks: model.recentAsks
        )
    }

    var actions: WaveActions {
        let model = model, player = container.playerService, toasts = toasts
        let startsOnSteer = startsOnSteer
        let playerState = container.playerState
        /// Поворот, который включает волну: только принятый сервером и если за это время не включили другое.
        let steer: @MainActor @Sendable (_ turn: @MainActor () async -> Bool) async -> Bool = { @MainActor turn in
            let head = playerState.queue.first?.id
            guard await turn() else { return false }
            if startsOnSteer, !model.isPlayingWave, playerState.queue.first?.id == head {
                await model.start(afterTurn: true)
            }
            return true
        }
        return WaveActions(
            start: { Task { await model.start() } },
            retry: { Task { await model.retry() } },
            shuffleLibrary: {
                Task {
                    do { try await player.playSmartShuffle() } catch {
                        toasts?.showError(SmartShuffleControl.errorMessage(from: error))
                    }
                }
            },
            // Подпись курса меняется в момент нажатия (pendingCourse), хаптика тут же.
            nudge: { dir in
                HapticFeedback.light.trigger()
                Task { await steer { await model.nudge(dir) } }
            },
            setCourse: { p in
                // Точка остаётся там, куда её поставили, пока сервер не ответит новым курсом.
                model.draftCourse = (p.x, p.y)
                Task {
                    await steer {
                        let isAccepted = await model.setCourse(x: p.x, y: p.y)
                        if let d = model.draftCourse, d.x == p.x, d.y == p.y { model.draftCourse = nil }
                        return isAccepted
                    }
                }
            },
            setDraft: { p in model.draftCourse = p.map { ($0.x, $0.y) } },
            reset: {
                HapticFeedback.light.trigger()
                Task { await steer { await model.reset() } }
            },
            setTune: { tune in Task { await steer { await model.setTune(tune) } } },
            ask: { text in await steer { await model.ask(text) } },
            askDraft: Binding(get: { model.askDraft }, set: { model.askDraft = $0 }),
            // Тост только после ответа: ошибку звезды или сервера модель показывает сама.
            toggleLike: {
                let current = model.current
                let wasLiked = model.isCurrentLiked
                Task {
                    guard await model.toggleLike() else { return }
                    toasts?.show(wasLiked ? "Убрано из любимого" : "Добавлено в любимое",
                                 style: .success, duration: 2.5, coverArtId: current?.coverId)
                }
            },
            // Тост с «Вернуть» показывает модель: событие уходит, когда он закрылся.
            dislike: { Task { await model.dislike() } },
            hide: { kind in
                guard let track = model.current else { return }
                model.hide(kind, track: track)
            },
            skip: { Task { await model.skip() } },
            previous: {
                Task {
                    do { try await player.skipToPrevious() } catch { toasts?.showError("Не удалось переключить песню") }
                }
            },
            previousTrack: {
                Task {
                    do { try await player.skipToPreviousTrack() } catch { toasts?.showError("Не удалось переключить песню") }
                }
            },
            togglePlay: { Task { await player.togglePlayPause() } },
            seek: { t in Task { await player.seek(to: t) } }
        )
    }
}

private struct WaveScreenWired: View {
    let container: AppContainer
    let model: WaveModel

    @Environment(DominantColorExtractor.self) private var colorExtractor
    @Environment(ArtworkImageCache.self) private var artworkCache
    @Environment(ToastService.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// nil до появления: первый кадр в цвете обложки из кэша, как у полного плеера.
    @State private var palette: WaveRoomPalette?

    var body: some View {
        let wiring = WaveWiring(container: container, model: model, toasts: toasts)
        let data = wiring.data
        let palette = self.palette ?? .initial(coverId: data.current?.coverId) { colorExtractor.cachedColor(for: $0) }
        WaveScreenContent(data: data, actions: wiring.actions, player: container.playerState, palette: palette, style: .wide)
            .onAppear { if self.palette == nil { self.palette = palette } }
            .task(id: data.current?.coverId) { await loadPalette(for: data.current?.coverId, shown: palette) }
            .task { await model.prepare() }
            // Ушёл с экрана до конца окна «Вернуть»: «Не нравится» уходит сразу.
            .onDisappear { model.commitPendingDislike() }
    }

    private func loadPalette(for coverId: String?, shown: WaveRoomPalette) async {
        let binding = Binding { palette ?? shown } set: { palette = $0 }
        await WaveRoomPalette.follow(coverId, palette: binding, colorExtractor: colorExtractor,
                                     artworkCache: artworkCache, reduceMotion: reduceMotion)
    }
}

extension WaveRoomPalette {
    /// Цвет комнаты из обложки текущего трека, наплывом. Не извлёкся: комната остаётся прежней.
    @MainActor
    static func follow(_ coverId: String?, palette: Binding<WaveRoomPalette>, colorExtractor: DominantColorExtractor,
                       artworkCache: ArtworkImageCache, reduceMotion: Bool) async {
        // Нет в кэше: считается вне главного потока, на смене трека под сдвигом обложки.
        guard let coverId,
              let color = await colorExtractor.resolveColor(for: coverId, artworkCache: artworkCache, tier: .grid)
        else { return }
        let next = WaveRoomPalette(color: color)
        guard !next.isNeutral || palette.wrappedValue.isNeutral, next != palette.wrappedValue else { return }
        withAnimation(WaveMotion.pick(WaveMotion.room, reduceMotion: reduceMotion)) { palette.wrappedValue = next }
    }
}

// MARK: - Раскладка

/// Экран из значений: комната и раскладка Mac или iPhone.
struct WaveScreenContent: View {
    let data: WaveScreenData
    let actions: WaveActions
    let player: PlayerState?
    let palette: WaveRoomPalette
    let style: WaveScreenStyle

    var body: some View {
        ZStack {
            // Комната перетекает из цвета в цвет наплывом.
            WaveRoomBackground(palette: palette)
                .id(palette)
                .transition(.opacity)
            switch style {
            case .wide: WaveWideLayout(data: data, actions: actions, player: player, accent: palette.accent)
            case .compact: WaveCompactLayout(data: data, actions: actions, player: player, accent: palette.accent)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Шапка левой колонки: что играет или с чего начнёт.
struct WaveHeadline {
    let title: String
    let titleId: String
    let showsTail: Bool
    let artist: String
    let meta: String
    let isNew: Bool

    init(_ data: WaveScreenData) {
        // Плеер играет не волну (и при ошибке волны): шапка как в покое, а не голова очереди волны
        // крупно, будто звучит она.
        let playingElsewhere = data.isWave && (data.isReady || data.failure != nil) && !data.isPlayingWave
        if !data.isIdle, !playingElsewhere, let t = data.current {
            title = t.title
            titleId = t.id
            showsTail = true
            artist = t.artist
            meta = t.album
            isNew = t.isNew
            return
        }
        title = "Волна"
        titleId = "wave"
        showsTail = false
        isNew = false
        if let first = data.current {
            // Предлог держится за следующим словом, дефис в имени («blink-182») строку не рвёт.
            artist = "Начнёт с\u{00A0}" + WaveText.nextLine(first).replacingOccurrences(of: "-", with: "-\u{2060}")
        } else {
            // Ошибку говорит одна строка под шапкой (WaveSay), здесь её не повторяем.
            artist = "Из твоей библиотеки"
        }
        meta = ""
    }
}

private struct WaveWideLayout: View {
    let data: WaveScreenData
    let actions: WaveActions
    let player: PlayerState?
    let accent: Color

    @FocusState private var askFocused: Bool
    @State private var hoverRef: String?
    @State private var isDragging = false
    @Environment(\.waveEscape) private var escape

    private let padding = EdgeInsets(top: 24, leading: 48, bottom: 28, trailing: 48)
    /// Высота под обложкой: название, исполнитель, строка альбома, прогресс, кнопки, на iPad ещё инструменты.
    /// Ряду инструментов нужна ширина и при небольшой обложке.
    #if os(iOS)
    private let belowCover: CGFloat = 352 + WaveMetrics.phoneToolsHeight + CassetteSpacing.xs
    private let coverMin: CGFloat = 180
    private let columnMin: CGFloat = 340
    #else
    private let belowCover: CGFloat = 352
    private let coverMin = WaveMetrics.coverMin
    private let columnMin: CGFloat = 0
    #endif

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height - padding.top - padding.bottom
            let width = geo.size.width - padding.leading - padding.trailing - WaveMetrics.columnGap
            let cover = min(max(min(height - belowCover, width * 0.42), coverMin), WaveMetrics.coverMax)
            let column = max(cover, columnMin)
            HStack(alignment: .top, spacing: WaveMetrics.columnGap) {
                WaveNowColumn(data: data, actions: actions, player: player, accent: accent,
                              coverSize: cover, textWidth: column, compact: false, why: nil)
                    .frame(width: column)
                    .frame(maxHeight: .infinity)
                steer(narrow: width - column < Self.narrowSteer)
            }
            .padding(padding)
        }
        // В поле Esc сначала очищает и снимает фокус, «Назад» — следующим нажатием.
        .background {
            if let escape, !askFocused {
                Button(action: escape) { EmptyView() }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                    .accessibilityHidden(true)
            }
        }
    }

    /// iPad стоя: в такой колонке плашки по бокам карты закрывают точку курса, а подписи двух ползунков в ряд режутся.
    private static let narrowSteer: CGFloat = 440

    private func steer(narrow: Bool) -> some View {
        let suggesting = askFocused && askText.wrappedValue.isEmpty && data.canSteer && !data.isAsking
        let say = WaveSay.make(data, isDragging: isDragging, suggesting: suggesting)
        return VStack(spacing: 0) {
            WaveMapView(data: data, actions: actions, metrics: narrow ? .side : .mac, accent: accent,
                        highlightTrackId: hoverRef, isDragging: $isDragging)
                .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
                WaveSayView(say: say, actions: actions, lineHeight: 24, maxLines: 3,
                            onHoverRef: { hoverRef = $0 },
                            onSuggestion: { s in askText.wrappedValue = s; askFocused = true })
                    .frame(height: say.suggestions.isEmpty ? 16 + CassetteSpacing.s + 72 : nil, alignment: .top)
                if say.suggestions.isEmpty, data.isReady, !isDragging, let next = data.upNext.first {
                    WaveNextLine(track: next, onHoverRef: { hoverRef = $0 })
                }
            }
            // Своих фраз бывает на три строки: тогда блок подрастает, а не наезжает на поле.
            .frame(height: say.suggestions.isEmpty ? WaveMetrics.sayHeight : nil, alignment: .top)
            .frame(minHeight: WaveMetrics.sayHeight, alignment: .top)
            .padding(.top, CassetteSpacing.xl)
            WaveAskField(text: askText, focused: $askFocused, isAsking: data.isAsking,
                         blocked: WaveCourseText.blocked(data), onSubmit: { actions.send($0, clearing: askText) { askFocused = false } })
                .padding(.top, CassetteSpacing.l)
            if let tune = data.tune {
                WaveTuneControls(data: data, tune: tune, accent: accent, horizontal: !narrow,
                                 isSteering: $isDragging, actions: actions)
                    .padding(.top, CassetteSpacing.l)
            }
        }
    }

    /// Черновик в модели волны, как у листа курса на iPhone.
    private var askText: Binding<String> { actions.askDraft }
}

/// Левая колонка Mac и весь экран iPhone; на iPhone она же полный плеер для любого источника.
struct WaveNowColumn: View {
    let data: WaveScreenData
    let actions: WaveActions
    let player: PlayerState?
    let accent: Color
    /// Mac: размер обложки. На iPhone его считает WavePhoneStack от высоты экрана.
    let coverSize: CGFloat
    /// Ширина текста: на Mac равна обложке, на iPhone во всю колонку.
    let textWidth: CGFloat
    @Environment(\.appContainer) private var container
    let compact: Bool
    /// iPhone: ошибка под шапкой или подгрузка на месте прогресса (WaveSay.phoneStatus).
    let why: WaveSay?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let head = WaveHeadline(data)
        Group {
            if compact {
                // Со строкой «сейчас играет» блок встаёт с места прогресса, иначе на место строки кнопок.
                WavePhoneStack(holdsStart: showsStart && !showsElsewhere && !failedElsewhere, toolsHeight: phoneToolsHeight,
                               minCover: typeSize.isAccessibilitySize
                                   ? WavePhoneLayout.accessibilityMinCover : WavePhoneLayout.minCover,
                               fitsInfo: fitsNames) {
                    phoneCover
                    info(head)
                    controls
                    // Только для замера: место под прогресс держится и в покое.
                    WaveProgressRow(player: nil, isLive: false, fallbackDuration: 0, accent: .clear,
                                    enabled: false, onSeek: { _ in })
                        .hidden()
                        .accessibilityHidden(true)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    #if os(iOS)
                    // iPad стоя: высоты больше, чем нужно обложке, лишнее делится поровну над ней и под названием.
                    Spacer(minLength: 0)
                    #endif
                    WaveHeroCover(coverId: data.current?.coverId, size: coverSize,
                                  cornerRadius: WaveMetrics.macCoverRadius, dim: dim)
                        .frame(maxWidth: .infinity)
                    info(head)
                        .padding(.top, 26)
                    Spacer(minLength: 0)
                    controls
                }
            }
        }
        .animation(WaveMotion.leave, value: data.isIdle)
    }

    /// Вместо прогресса и кнопок «Включить волну» или «Продолжить волну».
    private var showsStart: Bool {
        data.isIdle || (data.isReady && !data.isPlayingWave)
    }

    /// iPhone, вкладка «Волна»: плеер играет не волну. Над «Включить/Продолжить волну» строка того, что звучит.
    private var showsElsewhere: Bool {
        compact && showsStart && data.isWave && !data.isPlayingWave && playerHasSomething
    }

    /// iPhone: волна в ошибке, а плеер играет другое («Перемешать медиатеку», альбом). Вместо серых кнопок
    /// волны строка того, что звучит: ошибка с «Повторить» остаётся над ней и не заслоняет играющее.
    private var failedElsewhere: Bool {
        compact && data.failure != nil && data.isWave && !data.isPlayingWave && playerHasSomething
    }

    private var playerHasSomething: Bool {
        player?.currentTrack != nil || player?.isLiveStream == true
    }

    /// iPhone: громкость и ряд инструментов под кнопками при игре (WavePlayerTools).
    private var phoneToolsHeight: CGFloat {
        #if os(iOS)
        WaveMetrics.phoneToolsHeight
        #else
        0
        #endif
    }

    private var dim: WaveHeroCover.Dim {
        data.failure != nil ? .failed : data.isLoading ? .loading : .none
    }

    /// iPhone: обложку листают пальцем; размер приходит от WavePhoneStack.
    private var phoneCover: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            if data.current != nil {
                WaveSwipeCover(data: data, actions: actions, player: player, size: size,
                               column: textWidth, margin: WaveCompactLayout.margin)
            } else {
                WaveHeroCover(coverId: nil, size: size, cornerRadius: WaveMetrics.phoneCoverRadius, dim: dim)
            }
        }
    }

    /// Исполнитель и альбом играющего трека ведут на свои страницы, плеер сворачивается (как в Apple Music).
    /// Нет у строк, пока шапка не про играющий трек («Начнёт с …») и без сети, как в меню «…».
    private func links(for head: WaveHeadline) -> (artist: (() -> Void)?, album: (() -> Void)?) {
        guard let player, let track = player.currentTrack, track.id == head.titleId,
              container?.serverState.isOnline == true else { return (nil, nil) }
        let container = container
        return (track.artist == nil ? nil : { goToPlayingArtist(playerState: player, container: container) },
                track.albumId == nil ? nil : { postNavigateToAlbum(track: track) })
    }

    @ViewBuilder
    private func link<Label: View>(_ hint: String, id: String, reach: EdgeInsets, action: (() -> Void)?,
                                   @ViewBuilder label: () -> Label) -> some View {
        if let action {
            Button(action: action) {
                label()
                    .frame(minWidth: compact ? 44 : nil, alignment: .leading)
                    .padding(reach)
                    .contentShape(Rectangle())
            }
                .buttonStyle(.plain)
                .accessibilityHint(Text(verbatim: hint))
                .accessibilityIdentifier(id)
                .padding(EdgeInsets(top: -reach.top, leading: 0, bottom: -reach.bottom, trailing: 0))
        } else {
            label()
        }
    }

    /// iPhone: строки мельче 44 pt, поэтому зона пальца шире их: у исполнителя вверх на название,
    /// у альбома вниз до ползунка (он лежит выше и своё забирает). Вёрстка этого не видит.
    private var artistReach: EdgeInsets {
        EdgeInsets(top: compact ? 24 : 0, leading: 0, bottom: 0, trailing: 0)
    }
    private var albumReach: EdgeInsets {
        EdgeInsets(top: compact ? 2 : 0, leading: 0, bottom: compact ? 28 : 0, trailing: 0)
    }

    /// iPhone, крупный шрифт специальных возможностей: исполнителю и альбому столько строк, сколько оставит
    /// им самая маленькая обложка. С текстом ошибки ниже строк остаётся как при обычном шрифте.
    private var fitsNames: Bool { compact && typeSize.isAccessibilitySize && why == nil }

    private func info(_ head: WaveHeadline) -> some View {
        let links = links(for: head)
        return VStack(alignment: .leading, spacing: 0) {
            WaveTitleBlock(title: head.title, key: head.titleId, width: textWidth,
                           sizes: compact ? WaveMetrics.phoneTitleSizes : WaveMetrics.macTitleSizes,
                           maxHeight: compact ? WaveMetrics.phoneTitleMaxHeight : WaveMetrics.macTitleMaxHeight,
                           showsTail: head.showsTail)
            // Исполнитель и альбом сменяются тем же наплывом, что и название, а не раньше него.
            Group {
                if fitsNames {
                    ViewThatFits(in: .vertical) {
                        names(head, links: links, artistLines: 4, albumLines: 3)
                        names(head, links: links, artistLines: 3, albumLines: 2)
                        names(head, links: links, artistLines: 2, albumLines: 1)
                    }
                    // Крупнее строки уже больше самого названия и не помещаются целиком.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                } else {
                    names(head, links: links, artistLines: 2, albumLines: 1)
                }
            }
            .id(head.titleId)
            .transition(WaveMotion.swap(reduceMotion: reduceMotion))
            // Подгрузка стоит на месте прогресса (progressSlot), здесь только ошибка.
            if let why, loadingStatus == nil {
                WavePhoneWhy(say: why)
                    .padding(.top, CassetteSpacing.s)
                if why.showsRetry {
                    WavePhoneFailureActions(say: why, actions: actions)
                        .padding(.top, CassetteSpacing.m)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func names(_ head: WaveHeadline, links: (artist: (() -> Void)?, album: (() -> Void)?),
                       artistLines: Int, albumLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Длинное «Начнёт с …» уходит во вторую строку, а не в многоточие.
            link("Открыть исполнителя", id: "player-artist", reach: artistReach, action: links.artist) {
                Text(verbatim: head.artist)
                    .font(.cassetteWaveArtist)
                    .foregroundStyle(WaveColors.label)
                    .lineLimit(artistLines)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, compact ? CassetteSpacing.s : CassetteSpacing.m)
            if !head.meta.isEmpty || head.isNew {
                link("Открыть альбом", id: "player-album", reach: albumReach, action: links.album) {
                    Text(verbatim: ([head.meta] + (head.isNew ? ["новое"] : [])).filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.cassetteWaveMeta)
                        .foregroundStyle(WaveColors.secondary)
                        .lineLimit(albumLines)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, compact ? 1 : CassetteSpacing.xs)
            }
        }
    }

    @ViewBuilder
    private var controls: some View {
        if showsStart {
            // Плеер играет не волну (альбом, поиск): листать волну нечем, вместо серых кнопок — вернуться в неё.
            let title = data.isIdle ? "Включить волну" : "Продолжить волну"
            Group {
                if compact {
                    VStack(spacing: CassetteSpacing.m) {
                        if showsElsewhere, let player {
                            WavePlayingElsewhereRow(player: player)
                        }
                        WavePhoneStartBlock(title: title, data: data, actions: actions, tint: accent)
                    }
                } else {
                    WaveStartButton(title: title, enabled: true, action: actions.start)
                }
            }
            .transition(WaveMotion.swap(reduceMotion: reduceMotion))
        } else if failedElsewhere, let player {
            WavePlayingElsewhereRow(player: player, singleLine: true)
                .transition(WaveMotion.swap(reduceMotion: reduceMotion))
        } else {
            VStack(spacing: 0) {
                progressSlot
                    .padding(.top, compact ? 0 : CassetteSpacing.xl)
                WaveTransportControls(data: data, actions: actions, player: player, accent: accent, compact: compact)
                    .padding(.top, compact ? 0 : 6)
                #if os(iOS)
                if data.isPlayingWave, let player {
                    WavePlayerTools(data: data, actions: actions, player: player)
                        .padding(.top, CassetteSpacing.xs)
                }
                #endif
            }
            .transition(WaveMotion.swap(reduceMotion: reduceMotion))
        }
    }

    /// iPhone, пока волна включается: строка подгрузки.
    private var loadingStatus: WaveSay? {
        compact && data.isLoading ? why : nil
    }

    /// Прогресс, а пока волна включается — строка подгрузки на его месте и в его высоту:
    /// когда волна заиграет, ни обложка, ни кнопки не сдвинутся.
    private var progressSlot: some View {
        ZStack(alignment: .leading) {
            WaveProgressRow(player: player, isLive: data.isPlayingWave,
                            fallbackDuration: TimeInterval(data.current?.duration ?? 0),
                            accent: accent, enabled: data.isReady, onSeek: actions.seek)
                .opacity(loadingStatus == nil ? 1 : 0)
                .animation(loadingStatus == nil ? WaveMotion.swapIn(reduceMotion: reduceMotion)
                                                : WaveMotion.swapOut(reduceMotion: reduceMotion),
                           value: loadingStatus == nil)
                .accessibilityHidden(loadingStatus != nil)
            if let loadingStatus {
                WavePhoneWhy(say: loadingStatus)
                    .transition(WaveMotion.swap(reduceMotion: reduceMotion))
            }
        }
        .animation(WaveMotion.pick(WaveMotion.leave, reduceMotion: reduceMotion), value: loadingStatus == nil)
    }
}

/// iPhone: ошибка с красной точкой под шапкой или подгрузка со спиннером на месте прогресса, до двух строк.
/// Не влезло — многоточие, тап открывает лист «Курс волны», где текст целиком.
private struct WavePhoneWhy: View {
    let say: WaveSay

    @Environment(\.openWaveCourse) private var openCourse
    /// Половина высоты прописной шрифта текста: на ней центр точки и спиннера, вровень с первой строкой.
    @ScaledMetric(relativeTo: .subheadline) private var markLift: CGFloat = 5.5
    /// Две строки текста ошибки; растёт с Dynamic Type, иначе на крупном шрифте влезало полстроки.
    @ScaledMetric(relativeTo: .subheadline) private var twoLines: CGFloat = 40

    var body: some View {
        if let openCourse {
            Button(action: openCourse) { content }
                .buttonStyle(.plain)
                .accessibilityHint(Text(verbatim: "Открыть курс волны"))
        } else {
            content
        }
    }

    private var content: some View {
        HStack(alignment: .firstTextBaseline, spacing: CassetteSpacing.s) {
            Group {
                switch say.mark {
                case .failure:
                    Circle().fill(WaveColors.failure).frame(width: 8, height: 8)
                case .spinner:
                    WaveSpinner()
                case .none:
                    EmptyView()
                }
            }
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + markLift }
            // Место под обложкой рассчитано на две строки: при крупном шрифте их не влезет,
            // тогда одна, тоже с многоточием.
            ViewThatFits(in: .vertical) {
                text.lineLimit(2)
                text.lineLimit(1)
            }
            .truncationMode(.tail)
            .id(say.key)
        }
        .frame(maxWidth: .infinity, maxHeight: twoLines, alignment: .topLeading)
        .contentShape(Rectangle())
    }

    /// Один Text: у ViewThatFits каждый вариант должен быть одним видом.
    private var text: Text {
        let text = say.words.isEmpty
            ? Text(verbatim: say.label).foregroundStyle(WaveColors.label)
            : Text(Self.attributed(say.words)).foregroundStyle(WaveColors.secondary)
        return text.font(.cassetteWaveBody)
    }

    /// Слова одной строкой: названия треков жирнее и светлее, как в WaveRichText.
    static func attributed(_ words: [[WaveText.Piece]]) -> AttributedString {
        var out = AttributedString()
        for (i, word) in words.enumerated() {
            if i > 0 { out += AttributedString(" ") }
            for piece in word {
                var part = AttributedString(piece.text)
                if piece.ref != nil {
                    part.font = Font.cassetteWaveBody.weight(.semibold)
                    part.foregroundColor = WaveColors.label
                }
                out += part
            }
        }
        return out
    }
}

/// iPhone: под ошибкой явное «Повторить» и, если Navidrome отвечает, «Перемешать медиатеку»,
/// чтобы музыка играла и без волны (экран волны и лист курса). Не влезают в строку — встают друг под другом.
struct WavePhoneFailureActions: View {
    let say: WaveSay
    let actions: WaveActions

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CassetteSpacing.s) { buttons(fixed: true) }
            VStack(alignment: .leading, spacing: CassetteSpacing.s) { buttons(fixed: false) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func buttons(fixed: Bool) -> some View {
        capsule("Повторить", prominent: true, fixed: fixed, action: actions.retry)
        if say.showsShuffle {
            capsule("Перемешать медиатеку", prominent: false, fixed: fixed, action: actions.shuffleLibrary)
        }
    }

    /// В ряд подписи в одну строку; в колонке (крупный шрифт) переносятся, иначе капсула
    /// шире экрана и раздвигает за край всю колонку вместе с текстом ошибки.
    private func capsule(_ title: String, prominent: Bool, fixed: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.cassetteWaveMeta.weight(.semibold))
                .foregroundStyle(prominent ? WaveColors.onLabel : WaveColors.label)
                .lineLimit(fixed ? 1 : 2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: fixed, vertical: true)
                .padding(.vertical, fixed ? 0 : CassetteSpacing.xs)
                .padding(.horizontal, CassetteSpacing.l)
                .frame(minHeight: CassetteHitTarget.minimum)
                .background(prominent ? WaveColors.label : WaveColors.fill, in: shape(fixed: fixed))
                .contentShape(shape(fixed: fixed))
        }
        .buttonStyle(WavePressStyle())
    }

    /// Две строки в капсуле срезало бы её скруглениями, поэтому в колонке углы меньше.
    private func shape(fixed: Bool) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: fixed ? CassetteCornerRadius.pill : CassetteCornerRadius.hero,
                         style: .continuous)
    }
}

/// iPhone: колонка «сейчас играет» во весь экран. Ей же рисуется полный плеер (PhonePlayerView).
struct WaveCompactLayout: View {
    let data: WaveScreenData
    let actions: WaveActions
    let player: PlayerState?
    let accent: Color

    /// Поля колонки до краёв экрана.
    static let margin: CGFloat = 24

    var body: some View {
        // Низ safe area уже над плашкой «Курс» (tabViewBottomAccessory на iOS 26, safeAreaInset на 18).
        // Плашку не мерить: UIKit держит её копии в разных хостах, их рамки в .global разные (737 и 2),
        // и запись замера в состояние гоняла раскладку по кругу до падения AttributeGraph.
        // Высоту делит WavePhoneStack: обложка забирает всё, что не заняли текст и кнопки.
        GeometryReader { geo in
            let width = geo.size.width - 2 * Self.margin
            let why = WaveSay.phoneStatus(data)
            WaveNowColumn(data: data, actions: actions, player: player, accent: accent,
                          coverSize: 0, textWidth: width, compact: true, why: why)
                .frame(width: width)
                .padding(.horizontal, Self.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
