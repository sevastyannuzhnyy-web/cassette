import SwiftUI

#if os(iOS)
/// iPhone, вкладка «Волна»: «Что включить?». Любимое вперемешку с другим, разных вайбов, под время
/// суток; тап по треку включает его, и волна идёт от него. «Скажи словами» и «Точнее» открывают лист курса.
/// На сервере нет волны: подборка из медиатеки, без курса и вайбов.
struct WavePicksScreen: View {
    @Environment(\.appContainer) private var container

    var body: some View {
        if let container {
            WavePicksWired(container: container, model: container.waveModel)
        }
    }
}

private struct WavePicksWired: View {
    let container: AppContainer
    let model: WaveModel

    @Environment(ToastService.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var scaledCover: CGFloat = 52
    /// На крупном шрифте обложка растёт не дальше 72: иначе съедает треть строки и название режется до пары слов.
    private var coverSize: CGFloat { min(scaledCover, 72) }
    @State private var sheet: Sheet?
    @State private var songToAddToPlaylist: DisplayableSong?
    @State private var isAskingPassword = false
    @Environment(ArtworkImageCache.self) private var artworkImageCache

    private enum Sheet: Identifiable {
        case ask, course
        var id: Self { self }
    }

    /// Идёт pull-to-refresh: у него свой системный спиннер, стрелка «Другие треки» не крутится вторым.
    @State private var isPullRefreshing = false

    /// Первая строка списка: новый список открывается с неё.
    private static let topRowID = "picks-top"

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if !model.isAbsent {
                    steerRow.id(Self.topRowID)
                    vibeRow
                } else if model.picksFallback != .library {
                    fallbackNotice
                        .listRowSeparator(.hidden)
                        .id(Self.topRowID)
                }
                content
            }
            .onChange(of: model.picksRevision) {
                let hasTopRow = !model.isAbsent || model.picksFallback != .library
                proxy.scrollTo(hasTopRow ? Self.topRowID : model.picks.first?.id, anchor: .top)
            }
        }
        .listStyle(.plain)
        .navigationTitle(Text(verbatim: "Что включить?"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await reload() } } label: {
                    if model.picksPhase == .loading, !isPullRefreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(model.picksPhase == .loading)
                .accessibilityLabel(Text(verbatim: "Другие треки"))
            }
        }
        .refreshable {
            isPullRefreshing = true
            await reload()
            isPullRefreshing = false
        }
        .task {
            async let prepared: Void = model.prepare()
            async let vibes: Void = model.loadVibes()
            // Подборка из телефона: возврат на экран снова спрашивает сервер, свою не перемешивает.
            if model.picks.isEmpty || model.picksFallback != nil { await reload(isAutoRetry: true) }
            await prepared
            await vibes
        }
        // Проверка при запуске узнала, что волны нет, или волна на сервере появилась.
        .onChange(of: model.isAbsent) {
            Task {
                async let prepared: Void = model.prepare()
                await reload(isAutoRetry: true)
                await prepared
            }
        }
        // Новый пароль сохранён: подборка, не загрузившаяся со старым, грузится заново.
        .onChange(of: container.serverState.credentialsRevision) { Task { await reload(isAutoRetry: true) } }
        .onChange(of: container.serverState.isOnline) { _, online in
            guard online, model.picksFallback != nil else { return }
            Task { await reload(isAutoRetry: true) }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // Устаревшую подборку с сервера не держим и при сбое: на её месте подборка из телефона.
            if model.picksAreStale {
                Task { await reload(keepsShown: false, isAutoRetry: true) }
            } else if model.picksFallback != nil {
                Task { await reload(isAutoRetry: true) }
            }
        }
        .sheet(item: $sheet) { sheet in
            WaveCourseSheetHost(focusesAsk: sheet == .ask, startsOnSteer: true)
        }
        .sheet(isPresented: $isAskingPassword) {
            ReenterPasswordSheet(serverService: container.serverService, server: container.serverState.activeServer)
        }
        .sheet(item: $songToAddToPlaylist) { song in
            AddToPlaylistSheet(song: song)
                .environment(artworkImageCache)
        }
    }

    // MARK: - Шапка

    /// «Скажи словами» во всю ширину и «Точнее»: оба открывают лист курса. Не влезают в строку
    /// (крупный шрифт) — стопкой, каждая во всю ширину, подпись не ломается внутри слова.
    /// Подборка из телефона: курс задаёт сервер, кнопки неактивны и под ними коротко почему.
    private var steerRow: some View {
        VStack(alignment: .leading, spacing: CassetteSpacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CassetteSpacing.s) {
                    askButton(inRow: true)
                    courseButton(fullWidth: false)
                }
                VStack(spacing: CassetteSpacing.s) {
                    askButton(inRow: false)
                    courseButton(fullWidth: true)
                }
            }
            .disabled(model.picksFallback != nil)
            .opacity(model.picksFallback == nil ? 1 : 0.5)
            fallbackNotice
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: CassetteSpacing.xs, leading: 16, bottom: CassetteSpacing.s, trailing: 16))
    }

    /// «Без сети», «Без сервера»: почему подборка из телефона.
    @ViewBuilder
    private var fallbackNotice: some View {
        if let notice = fallbackText(WaveDevicePicksText.notice) {
            HStack(spacing: 6) {
                Image(systemName: model.picksFallback == .authFailed ? "key" : "wifi.slash")
                    .accessibilityHidden(true)
                Text(verbatim: notice)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    /// В строке подпись не переносится: иначе ViewThatFits принимает строку за влезшую,
    /// и «Скажи словами» ломается по буквам. Стопкой переносится по словам.
    private func askButton(inRow: Bool) -> some View {
        Button { sheet = .ask } label: {
            // Значок как у поля «Скажи словами» в листе курса: голоса там нет, только текст.
            // Не Label: в строке List он сжимается, как у «Точнее».
            HStack(spacing: 6) {
                Image(systemName: "bubble.left")
                Text(verbatim: "Скажи словами")
                    .fixedSize(horizontal: inRow, vertical: false)
            }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .frame(minHeight: 44)
                .background(CassetteColors.backgroundSecondary, in: pillShape)
                .contentShape(pillShape)
        }
        .accessibilityHint(Text(verbatim: fallbackText(WaveDevicePicksText.steer) ?? "Описать, что хочется послушать"))
    }

    // MARK: - Вайбы

    /// Подборка из телефона: вайбы знает только сервер, их не показываем.
    private var showsVibes: Bool { model.picksFallback == nil && !model.vibes.isEmpty }

    @ViewBuilder
    private var vibeRow: some View {
        if showsVibes {
            WaveVibeShelf(model: model)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: CassetteSpacing.m, leading: 0, bottom: CassetteSpacing.l, trailing: 0))
        }
    }

    private func courseButton(fullWidth: Bool) -> some View {
        Button { sheet = .course } label: {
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
                .background(CassetteColors.backgroundSecondary, in: pillShape)
                .contentShape(pillShape)
        }
        .accessibilityHint(Text(verbatim: fallbackText(WaveDevicePicksText.steer) ?? "Курс волны на карте и ручки"))
    }

    /// Подпись подборки из телефона по причине; nil, пока подборка с сервера.
    private func fallbackText(_ text: (WavePicksFallback, Bool) -> String) -> String? {
        model.picksFallback.map { text($0, container.serverState.isOnline) }
    }

    /// В одну строку капсула, на крупном шрифте в две — скруглённый прямоугольник с тем же радиусом.
    private var pillShape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    // MARK: - Список и состояния

    @ViewBuilder
    private var content: some View {
        if !model.picks.isEmpty {
            ForEach(model.picks) { pick in
                row(pick)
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
            Button { Task { await reload() } } label: {
                Text(verbatim: "Повторить").fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            if showsShuffle {
                Button { shuffleLibrary() } label: {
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
                Button { isAskingPassword = true } label: {
                    Text(verbatim: "Ввести пароль").fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
            }
            openDownloadsLink
            Button { Task { await reload() } } label: {
                Text(verbatim: "Повторить")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CassetteSpacing.xxl)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private var openDownloadsLink: some View {
        let link = NavigationLink(value: HomeDestination.libraryDownloads) {
            Text(verbatim: "Открыть «Загрузки»").fontWeight(.semibold)
        }
        if model.picksFallback == .authFailed {
            link.buttonStyle(.bordered)
        } else {
            link.buttonStyle(.borderedProminent)
        }
    }

    private func row(_ pick: WavePick) -> some View {
        let playingId = model.isPlayingWave ? model.current?.id
            : model.picksFallback != nil ? container.playerState.currentTrack?.id : nil
        let isCurrent = playingId == pick.id
        let isPlaying = isCurrent && container.playerState.playbackState == .playing
        // Текущий на паузе: тап снимает с паузы, волна не перезапускается.
        let start = {
            guard !isPlaying else { return }
            HapticFeedback.light.trigger()
            Task {
                if isCurrent {
                    await container.playerService.resume()
                } else if model.picksFallback != nil {
                    await model.playFromDevice(pick)
                } else {
                    await model.play(pick: pick)
                }
            }
        }
        return Button(action: start) {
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
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isCurrent ? CassetteColors.accent : .primary)
                        .lineLimit(isLargeType ? 3 : 2)
                    pickSubtitle(pick)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Подпись на самой кнопке: обёртка `accessibilityElement` давала второй элемент с другим текстом.
        .accessibilityLabel(Text(verbatim: [WavePicksText.clean(pick.track.title), pick.track.artist, pick.reason]
            .filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityHint(Text(verbatim: isPlaying ? "Играет" : isCurrent ? "На паузе, включить"
            : model.isAbsent ? "Включить" : "Включить, волна пойдёт от этого трека"))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        // Долгое нажатие: пункты трека, как в остальных списках; «Слушать» включает волну от него, как тап.
        .contextMenu {
            SongMenuItems(song: pick.track.displayableSong,
                          isFavorite: container.favoritesService.isFavorite(itemType: .song, itemId: pick.id),
                          onPlay: start, onAddToPlaylist: { songToAddToPlaylist = $0 })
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
    private func pickSubtitle(_ pick: WavePick) -> some View {
        let reason = WavePicksText.reason(pick.reason, loved: pick.loved)
        let artist = HStack(spacing: 4) {
            if pick.loved {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .accessibilityHidden(true)
            }
            Text(verbatim: pick.track.artist)
                .lineLimit(isLargeType ? 2 : 1)
        }
        if isLargeType {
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

    private var isLargeType: Bool { dynamicTypeSize.isAccessibilitySize }

    // MARK: - Действия

    /// Новая подборка. Не пришла: старая с сервера остаётся (ошибка тостом), иначе подборка из телефона.
    private func reload(keepsShown: Bool = true, isAutoRetry: Bool = false) async {
        async let vibes: Void = model.loadVibes()
        await model.loadPicks(device: { await deviceSongs() }, keepsShown: keepsShown, isAutoRetry: isAutoRetry)
        await vibes
    }

    private func deviceSongs() async -> [WaveDeviceSong] {
        guard let serverId = container.serverState.activeServer?.id else { return [] }
        return await WaveDevicePicks.load(modelContainer: container.modelContainer, serverId: serverId,
                                          stats: container.statsService, cache: container.audioStreamCache)
    }

    private func shuffleLibrary() {
        let player = container.playerService
        Task {
            do { try await player.playSmartShuffle() } catch {
                toasts.showError(SmartShuffleControl.errorMessage(from: error))
            }
        }
    }
}
#endif
