import SwiftUI

// Общее у «Что включить?» на iPhone и широком экране: загрузка, строки, состояния.

/// Данные и действия подборки: оба вида зовут одни и те же функции.
struct WavePicksFeed {
    let container: AppContainer
    let model: WaveModel
    let toasts: ToastService
    /// Идёт pull-to-refresh: у него свой системный спиннер, стрелка «Другие треки» не крутится вторым.
    @Binding var isPullRefreshing: Bool
    @Binding var isAskingPassword: Bool
    @Binding var songToAddToPlaylist: DisplayableSong?

    /// Новая подборка. Не пришла: старая с сервера остаётся (ошибка тостом), иначе подборка из телефона.
    func reload(keepsShown: Bool = true, isAutoRetry: Bool = false) async {
        async let vibes: Void = model.loadVibes()
        await model.loadPicks(device: { await deviceSongs() }, keepsShown: keepsShown, isAutoRetry: isAutoRetry)
        await vibes
    }

    func pullToRefresh() async {
        isPullRefreshing = true
        await reload()
        isPullRefreshing = false
    }

    private func deviceSongs() async -> [WaveDeviceSong] {
        guard let serverId = container.serverState.activeServer?.id else { return [] }
        return await WaveDevicePicks.load(modelContainer: container.modelContainer, serverId: serverId,
                                          stats: container.statsService, cache: container.audioStreamCache)
    }

    func shuffleLibrary() {
        let player = container.playerService
        Task {
            do { try await player.playSmartShuffle() } catch {
                toasts.showError(SmartShuffleControl.errorMessage(from: error))
            }
        }
    }

    var steerFallback: WavePicksFallback? {
        .steering(picks: model.picksFallback, isOnline: container.serverState.isOnline)
    }

    /// Подпись по причине; nil, пока сервер волны на связи.
    func fallbackText(_ text: (WavePicksFallback, Bool) -> String) -> String? {
        steerFallback.map { text($0, container.serverState.isOnline) }
    }

    /// Подборка из телефона: вайбы знает только сервер, их не показываем.
    var showsVibes: Bool { model.picksFallback == nil && !model.vibes.isEmpty }

    func isCurrent(_ pick: WavePick) -> Bool {
        let playingId = model.isPlayingWave ? model.current?.id
            : model.picksFallback != nil ? container.playerState.currentTrack?.id : nil
        return playingId == pick.id
    }

    func isPlaying(_ pick: WavePick) -> Bool {
        isCurrent(pick) && container.playerState.playbackState == .playing
    }

    /// Тап по текущему ставит на паузу и снимает с неё, волна не перезапускается. «Слушать» в меню паузу не ставит.
    func start(_ pick: WavePick, mayPause: Bool = true) {
        let isCurrent = isCurrent(pick)
        if !mayPause, isPlaying(pick) { return }
        HapticFeedback.light.trigger()
        Task {
            if isCurrent {
                await container.playerService.togglePlayPause()
            } else if model.picksFallback != nil {
                await model.playFromDevice(pick)
            } else {
                await model.play(pick: pick)
            }
        }
    }
}

/// Когда подборка грузится сама, и её листы. Стоит над обеими раскладками: смена ширины окна ничего не перезагружает.
struct WavePicksLifecycle: ViewModifier {
    let feed: WavePicksFeed

    @Environment(\.scenePhase) private var scenePhase
    @Environment(ArtworkImageCache.self) private var artworkImageCache

    func body(content: Content) -> some View {
        let model = feed.model, server = feed.container.serverState
        content
            .task {
                async let prepared: Void = model.prepare()
                // Подборка из телефона: возврат на экран снова спрашивает сервер, свою не перемешивает.
                if model.picks.isEmpty || model.picksFallback != nil {
                    await feed.reload(isAutoRetry: true)
                } else {
                    await model.loadVibes()
                }
                await prepared
            }
            // Проверка при запуске узнала, что волны нет, или волна на сервере появилась.
            .onChange(of: model.isAbsent) {
                Task {
                    async let prepared: Void = model.prepare()
                    await feed.reload(isAutoRetry: true)
                    await prepared
                }
            }
            // Новый пароль сохранён: подборка, не загрузившаяся со старым, грузится заново.
            .onChange(of: server.credentialsRevision) { Task { await feed.reload(isAutoRetry: true) } }
            .onChange(of: server.isOnline) { _, online in
                guard online, model.picksFallback != nil else { return }
                Task { await feed.reload(isAutoRetry: true) }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                // Устаревшую подборку с сервера не держим и при сбое: на её месте подборка из телефона.
                if model.picksAreStale {
                    Task { await feed.reload(keepsShown: false, isAutoRetry: true) }
                } else if model.picksFallback != nil {
                    Task { await feed.reload(isAutoRetry: true) }
                }
            }
            .sheet(isPresented: feed.$isAskingPassword) {
                ReenterPasswordSheet(serverService: feed.container.serverService, server: server.activeServer)
            }
            .sheet(item: feed.$songToAddToPlaylist) { song in
                AddToPlaylistSheet(song: song)
                    .environment(artworkImageCache)
            }
    }
}

/// «Другие треки»: стрелка, пока грузится — спиннер.
struct WavePicksReloadButton: View {
    let feed: WavePicksFeed

    var body: some View {
        let isLoading = feed.model.picksPhase == .loading
        Button { Task { await feed.reload() } } label: {
            if isLoading, !feed.isPullRefreshing {
                ProgressView()
                    #if os(macOS)
                    .controlSize(.small)
                    #endif
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .disabled(isLoading)
        .accessibilityLabel(Text(verbatim: "Другие треки"))
    }
}

/// «Без сети», «Без сервера»: почему подборка из телефона.
struct WavePicksNotice: View {
    let feed: WavePicksFeed

    var body: some View {
        if let notice = feed.fallbackText(WaveDevicePicksText.notice) {
            HStack(spacing: 6) {
                Image(systemName: feed.model.picksFallback == .authFailed ? "key" : "wifi.slash")
                    .accessibilityHidden(true)
                Text(verbatim: notice)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

/// Вид кнопки «Точнее».
struct WavePicksTuneLabel: View {
    var fullWidth = false

    var body: some View {
        // Не Label: в строке List он терял подпись, и значок стоял криво со сдвигом влево.
        HStack(spacing: 6) {
            Image(systemName: "slider.horizontal.3")
            Text(verbatim: "Точнее")
        }
            .fontWeight(.semibold)
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize()
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(CassetteColors.backgroundSecondary, in: Self.shape)
            .contentShape(Self.shape)
    }

    /// В одну строку капсула, на крупном шрифте в две — скруглённый прямоугольник с тем же радиусом.
    static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
}

// MARK: - Список и состояния

/// Строки подборки или то, что вместо них: загрузка, пусто, ошибка.
struct WavePicksContent: View {
    let feed: WavePicksFeed
    let style: WavePickRow.Style

    private var model: WaveModel { feed.model }

    var body: some View {
        if !model.picks.isEmpty {
            ForEach(model.picks) { pick in
                WavePickRow(feed: feed, pick: pick, style: style)
            }
        } else {
            switch model.picksPhase {
            case .failed(let message):
                stateRow(message, showsShuffle: true)
            case .ready:
                if model.picksFallback == .library {
                    stateRow("Медиатека пустая", showsShuffle: false)
                } else if model.picksFallback != nil {
                    emptyDeviceRow
                } else {
                    stateRow("Подборка пустая", showsShuffle: false)
                }
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 200)
                    .listRowSeparator(.hidden)
            }
        }
    }

    private func stateRow(_ message: String, showsShuffle: Bool) -> some View {
        VStack(spacing: CassetteSpacing.m) {
            Text(verbatim: message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { Task { await feed.reload() } } label: {
                Text(verbatim: "Повторить").fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            if showsShuffle {
                Button { feed.shuffleLibrary() } label: {
                    Text(verbatim: "Перемешать медиатеку")
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CassetteSpacing.xxl)
        .listRowSeparator(.hidden)
    }

    /// Сервер не ответил, а в телефоне ничего: переключатель «Держать Любимое в телефоне» в «Загрузках».
    private var emptyDeviceRow: some View {
        VStack(spacing: CassetteSpacing.m) {
            Text(verbatim: "Скачанного нет")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if model.picksFallback == .authFailed {
                Button { feed.isAskingPassword = true } label: {
                    Text(verbatim: "Ввести пароль").fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                openDownloads.buttonStyle(.bordered)
            } else {
                openDownloads.buttonStyle(.borderedProminent)
            }
            Button { Task { await feed.reload() } } label: {
                Text(verbatim: "Повторить")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CassetteSpacing.xxl)
        .listRowSeparator(.hidden)
    }

    /// iPhone и iPad: страница в стеке вкладки; на маке «Загрузки» — раздел рейки.
    private var openDownloads: some View {
        let title = Text(verbatim: "Открыть «Загрузки»").fontWeight(.semibold)
        #if os(macOS)
        return Button {
            NotificationCenter.default.post(name: .cassetteSelectSection, object: nil,
                                            userInfo: ["section": SidebarSection.downloads.rawValue])
        } label: { title }
        #else
        return NavigationLink(value: HomeDestination.libraryDownloads) { title }
        #endif
    }
}

/// Трек подборки: тап включает волну от него, долгое нажатие или правая кнопка — пункты трека.
struct WavePickRow: View {
    /// Размеры строки: iPhone или колонка рядом с картой.
    struct Style {
        let cover: CGFloat
        let coverMax: CGFloat
        let title: Font
        let subtitle: Font
        let verticalPadding: CGFloat

        static let phone = Style(cover: 52, coverMax: 72, title: .body, subtitle: .subheadline, verticalPadding: 7)
        #if os(macOS)
        static let wide = Style(cover: 44, coverMax: 44, title: .system(size: 16), subtitle: .system(size: 13),
                                verticalPadding: 6)
        #else
        static let wide = Style(cover: 44, coverMax: 72, title: .callout, subtitle: .footnote, verticalPadding: 6)
        #endif
    }

    let feed: WavePicksFeed
    let pick: WavePick
    let style: Style

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    /// На крупном шрифте обложка растёт не дальше `coverMax`: иначе съедает треть строки и название режется до пары слов.
    private var coverSize: CGFloat { min(style.cover * scale, style.coverMax) }

    var body: some View {
        let model = feed.model
        let isCurrent = feed.isCurrent(pick)
        let isPlaying = feed.isPlaying(pick)
        Button { feed.start(pick) } label: {
            HStack(spacing: 12) {
                WaveCover(id: pick.track.coverId, size: coverSize, cornerRadius: 8)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.black.opacity(0.45))
                            Image(systemName: "waveform")
                                .font(.system(size: coverSize * 0.4, weight: .semibold))
                                .foregroundStyle(.white)
                                .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: WavePicksText.clean(pick.track.title))
                        .font(style.title.weight(.semibold))
                        .foregroundStyle(isCurrent ? CassetteColors.accent : .primary)
                        .cassetteTitleLines(2)
                    subtitle
                        .font(style.subtitle)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, style.verticalPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Подпись на самой кнопке: обёртка `accessibilityElement` давала второй элемент с другим текстом.
        .accessibilityLabel(Text(verbatim: [WavePicksText.clean(pick.track.title), pick.track.artist, pick.reason]
            .filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityHint(Text(verbatim: isPlaying ? "Играет, поставить на паузу" : isCurrent ? "На паузе, включить"
            : model.isAbsent ? "Включить" : "Включить, волна пойдёт от этого трека"))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        // Пункты трека, как в остальных списках; «Слушать» включает волну от него, как тап.
        .contextMenu {
            SongMenuItems(song: pick.track.displayableSong,
                          isFavorite: feed.container.favoritesService.isFavorite(itemType: .song, itemId: pick.id),
                          onPlay: { feed.start(pick, mayPause: false) }, onAddToPlaylist: { feed.songToAddToPlaylist = $0 })
            // Подборка из телефона без сервера: скрытие некуда отправить.
            if model.picksFallback == nil, model.canHide(pick.id) {
                Section {
                    Menu {
                        WaveHideMenuItems { kind in
                            withAnimation { _ = model.hide(kind, track: pick.track) }
                        }
                    } label: {
                        Label {
                            Text(verbatim: "Не в волну")
                        } icon: {
                            Image(systemName: "eye.slash")
                        }
                    }
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }

    /// Звезда, артист и «· причина». В строку режется артист, причина целиком; на крупном шрифте
    /// причина своей строкой, ничего не режется.
    @ViewBuilder
    private var subtitle: some View {
        let reason = WavePicksText.reason(pick.reason, loved: pick.loved)
        let artist = HStack(spacing: 4) {
            if pick.loved {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .accessibilityHidden(true)
            }
            Text(verbatim: pick.track.artist)
                .cassetteSubtitleLines()
        }
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                artist
                if let reason { Text(verbatim: reason) }
            }
        } else {
            HStack(spacing: 4) {
                artist
                if let reason {
                    Text(verbatim: "· \(reason)")
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                }
            }
        }
    }
}
