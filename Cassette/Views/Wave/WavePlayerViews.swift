import SwiftUI

#if os(iOS)
// Полный плеер iPhone для любого источника: та же колонка, что на вкладке «Волна» (обложка листается,
// те же кнопки). Волна играет — данные и действия волны и курс (вид по WaveBlockVariant); иначе трек
// и очередь плеера, сердце FavoritesService, без курса и «Не нравится».

/// Полный плеер iPhone (из мини-плеера). Радио и iPad остаются в FullPlayerView.
struct PhonePlayerView: View {
    @Environment(\.appContainer) private var container
    @Environment(ToastService.self) private var toasts
    @Environment(DominantColorExtractor.self) private var colorExtractor
    @Environment(ArtworkImageCache.self) private var artworkCache
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    @State private var palette = WaveRoomPalette.neutral
    @State private var showingCourse = false
    /// Сердце меняется по нажатию, пока звезда идёт до сервера.
    @State private var pendingLike: PendingLike?

    private struct PendingLike {
        let id: String
        let liked: Bool
    }

    var body: some View {
        if let container {
            let model = container.waveModel
            let player = container.playerState
            let isWave = model.isPlayingWave
            let wiring = WaveWiring(container: container, model: model, toasts: toasts)
            let data = isWave ? wiring.data : playerData(player, model: model)
            let actions = isWave ? wiring.actions : playerActions(container, data: data)
            let page = ZStack {
                WaveRoomBackground(palette: palette)
                    .id(palette)
                    .transition(.opacity)
                WaveCompactLayout(data: data, actions: actions, player: player, accent: palette.accent)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isWave, WaveBlockVariant.current == .a { plaque }
            }
            Group {
                if isWave, WaveBlockVariant.current == .c {
                    // Курс в панели сверху, полоска «свернуть» над панелью.
                    NavigationStack {
                        page.modifier(WaveCourseToolbar { showingCourse = true })
                    }
                } else {
                    page
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { grabber }
            .environment(\.colorScheme, .dark)
            .environment(\.openWaveCourse, { showingCourse = true })
            .sheet(isPresented: $showingCourse) { WaveCourseSheetHost() }
            .task(id: data.current?.coverId) {
                await WaveRoomPalette.follow(data.current?.coverId, palette: $palette, colorExtractor: colorExtractor,
                                             artworkCache: artworkCache, reduceMotion: reduceMotion)
            }
        }
    }

    /// Тап сворачивает плеер (как и свайп вниз у zoom-перехода).
    private var grabber: some View {
        Button { dismiss() } label: {
            Capsule()
                .fill(WaveColors.tertiary)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "Свернуть плеер"))
    }

    private var plaque: some View {
        WaveCourseAccessoryHost { showingCourse = true }
            .frame(height: 52)
            .waveGlassCapsule()
            .padding(.horizontal, CassetteSpacing.l)
            .padding(.bottom, CassetteSpacing.xs)
    }

    private func playerData(_ player: PlayerState, model: WaveModel) -> WaveScreenData {
        let id = player.queue.indices.contains(player.currentIndex) ? player.queue[player.currentIndex].id : nil
        let liked = id.map { id in pendingLike.flatMap { $0.id == id ? $0.liked : nil } ?? model.isLiked(songId: id) } ?? false
        return .player(queue: player.queue, currentIndex: player.currentIndex, liked: liked)
    }

    private func playerActions(_ container: AppContainer, data: WaveScreenData) -> WaveActions {
        let service = container.playerService, favorites = container.favoritesService, toasts = toasts
        return WaveActions(
            toggleLike: {
                guard let id = data.current?.id else { return }
                let wasLiked = data.isCurrentLiked
                pendingLike = PendingLike(id: id, liked: !wasLiked)
                Task {
                    do {
                        if wasLiked {
                            try await favorites.unstar(itemType: .song, itemId: id)
                        } else {
                            try await favorites.star(itemType: .song, itemId: id)
                        }
                    } catch {
                        toasts.showError(wasLiked ? "Не удалось убрать из любимого" : "Не удалось добавить в любимое")
                    }
                    if pendingLike?.id == id { pendingLike = nil }
                }
            },
            skip: {
                Task {
                    do { try await service.skipToNext() } catch { toasts.showError("Не удалось переключить песню") }
                }
            },
            previous: {
                Task {
                    do { try await service.skipToPrevious() } catch { toasts.showError("Не удалось переключить песню") }
                }
            },
            togglePlay: { Task { await service.togglePlayPause() } },
            seek: { t in Task { await service.seek(to: t) } }
        )
    }
}

/// Под кнопками плеера: громкость и ряд «текст песни, AirPlay, очередь, …».
struct WavePlayerTools: View {
    let data: WaveScreenData
    var actions = WaveActions()
    let player: PlayerState

    @Environment(\.appContainer) private var container
    @Environment(\.openWaveCourse) private var openCourse
    @Environment(DominantColorExtractor.self) private var colorExtractor
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case lyrics, queue
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: CassetteSpacing.s) {
            VolumeSection(contentColor: WaveColors.label, secondaryContentColor: WaveColors.secondary)
            HStack {
                tool("quote.bubble", label: "Текст песни") { sheet = .lyrics }
                Spacer()
                if WaveBlockVariant.current == .b, data.isWave {
                    WaveCourseMenu(data: data, actions: actions, onOpen: openCourse) {
                        Image(systemName: "dial.medium")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(WaveColors.label)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    Spacer()
                }
                AirPlayRouteButton(tintColor: WaveColors.label)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel(Text(verbatim: "AirPlay"))
                Spacer()
                tool("list.bullet", label: "Очередь") { sheet = .queue }
                Spacer()
                PlayerTrackMenu(playerState: player, container: container,
                                whyThisTrack: data.isWave ? openCourse : nil) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(WaveColors.label)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(verbatim: "Ещё"))
            }
            .padding(.horizontal, CassetteSpacing.s)
        }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .lyrics: WaveLyricsSheet(player: player)
                // Порядок волны задаёт сервер, у радио очереди нет: перемешивание и повтор только у остальных.
                case .queue: WaveQueueSheet(player: player, showsModes: !data.isWave && !player.isLiveStream)
                }
            }
            // Текст песни белый, как в FullPlayerView: лист тёмный, в цвет комнаты, как «Курс волны».
            .background {
                LinearGradient(colors: [palette.surface, palette.bottom], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
            .preferredColorScheme(.dark)
        }
    }

    private var palette: WaveRoomPalette {
        data.current.flatMap { colorExtractor.cachedColor(for: $0.coverId) }.map { WaveRoomPalette(color: $0) } ?? .neutral
    }

    private func tool(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(WaveColors.label)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(WaveRoundButtonStyle())
        .accessibilityLabel(Text(verbatim: label))
    }
}

/// Текст песни листом; модель текста на каждый трек, как в FullPlayerView.
private struct WaveLyricsSheet: View {
    let player: PlayerState

    @Environment(\.appContainer) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: LyricsViewModel?

    var body: some View {
        NavigationStack {
            Group {
                if let viewModel {
                    LyricsView(viewModel: viewModel)
                        .padding(.horizontal, CassetteSpacing.m)
                } else {
                    ContentUnavailableView { Text(verbatim: "Текста нет") }
                }
            }
            .containerBackground(.clear, for: .navigation)
            .navigationTitle(Text(verbatim: player.currentTrack?.title ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { closeItem(dismiss) }
        }
        .presentationDragIndicator(.visible)
        .task(id: player.currentTrack?.id) {
            guard let track = player.currentTrack, let container,
                  let serverId = container.serverState.activeServer?.id else {
                viewModel = nil
                return
            }
            let model = LyricsViewModel(songId: track.id, serverId: serverId, lyricsService: container.lyricsService,
                                        playerService: container.playerService, playerState: player)
            viewModel = model
            await model.load()
        }
    }
}

/// Очередь листом: тот же список «Дальше», что в FullPlayerView.
private struct WaveQueueSheet: View {
    let player: PlayerState
    /// Шапка «Перемешать» и «Повтор» над списком.
    var showsModes = false

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showsModes {
                    WaveQueueModes(player: player)
                }
                InlineQueueList(playerState: player)
            }
            .scrollContentBackground(.hidden)
            .containerBackground(.clear, for: .navigation)
            .navigationTitle(Text(verbatim: "Дальше"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { closeItem(dismiss) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Шапка листа «Дальше», как в Apple Music: «Перемешать» и «Повтор» (выкл, всё, одна песня).
/// Включённая кнопка залита. Состояние держит PlayerService.
private struct WaveQueueModes: View {
    let player: PlayerState

    @Environment(\.appContainer) private var container

    var body: some View {
        let service = container?.playerService
        HStack(spacing: CassetteSpacing.m) {
            mode("shuffle", title: "Перемешать", isOn: player.isShuffled,
                 value: player.isShuffled ? "включено" : "выключено") {
                Task { await service?.toggleShuffle() }
            }
            mode(player.repeatMode.systemImage, title: "Повтор", isOn: player.repeatMode != .off,
                 value: repeatValue) {
                let next = player.repeatMode.next
                Task { await service?.setRepeatMode(next) }
            }
        }
        .padding(.horizontal, CassetteSpacing.l)
        .padding(.vertical, CassetteSpacing.s)
    }

    private var repeatValue: String {
        switch player.repeatMode {
        case .off: "выключен"
        case .all: "всё"
        case .one: "одна песня"
        }
    }

    @ViewBuilder
    private func mode(_ symbol: String, title: String, isOn: Bool, value: String,
                      action: @escaping () -> Void) -> some View {
        let button = Button {
            HapticFeedback.light.trigger()
            action()
        } label: {
            Label { Text(verbatim: title) } icon: {
                Image(systemName: symbol).contentTransition(.symbolEffect(.replace))
            }
            .fontWeight(.semibold)
            .foregroundStyle(isOn ? WaveColors.onLabel : WaveColors.label)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: value))
        if #available(iOS 26.0, *) {
            if isOn {
                button.buttonStyle(.glassProminent).tint(WaveColors.label)
            } else {
                button.buttonStyle(.glass)
            }
        } else {
            if isOn {
                button.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(WaveColors.label)
            } else {
                button.buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
        }
    }
}

/// Крестик листа текста и очереди.
private func closeItem(_ dismiss: DismissAction) -> some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
        Button { dismiss() } label: { Image(systemName: "xmark") }
            .accessibilityLabel(Text(verbatim: "Закрыть"))
    }
}
#endif
