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

    /// nil до появления: первый кадр берёт комнату из кэша цвета (WaveRoomPalette.initial), без наплыва от серого.
    @State private var palette: WaveRoomPalette?
    @State private var showingCourse = false

    var body: some View {
        if let container {
            let model = container.waveModel
            let player = container.playerState
            let isWave = model.isPlayingWave
            let wiring = WaveWiring(container: container, model: model, toasts: toasts)
            let data = isWave ? wiring.data : playerData(player, model: model)
            let actions = isWave ? wiring.actions : playerActions(container, model: model, data: data)
            let palette = self.palette ?? .initial(coverId: data.current?.coverId) { colorExtractor.cachedColor(for: $0) }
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
            // Полный плеер открыт поверх корня: свои тосты («Вернуть» после «Не нравится») здесь.
            // Внизу громкость и ряд инструментов, поэтому тост сверху, под полоской «свернуть».
            .preference(key: ToastAtTopKey.self, value: true)
            .toastOverlay()
            .safeAreaInset(edge: .top, spacing: 0) { grabber }
            .environment(\.colorScheme, .dark)
            .environment(\.openWaveCourse, { showingCourse = true })
            .sheet(isPresented: $showingCourse) { WaveCourseSheetHost() }
            .onDisappear { model.commitPendingDislike() }
            // Дальше комната меняется только через follow: смена песни перетекает, а не прыгает.
            .onAppear { if self.palette == nil { self.palette = palette } }
            .task(id: data.current?.coverId) {
                let binding = Binding { self.palette ?? palette } set: { self.palette = $0 }
                await WaveRoomPalette.follow(data.current?.coverId, palette: binding, colorExtractor: colorExtractor,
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
        // Пока звезда идёт до сервера, сердце — то, что нажали (WaveModel.pendingLike).
        let liked = id.map { model.isLiked(songId: $0) } ?? false
        return .player(queue: player.queue, currentIndex: player.currentIndex, liked: liked)
    }

    private func playerActions(_ container: AppContainer, model: WaveModel, data: WaveScreenData) -> WaveActions {
        let service = container.playerService, toasts = toasts
        return WaveActions(
            // То же правило, что у волны: сердце сразу, повтор во время запроса не снимает, ошибку покажет модель.
            toggleLike: {
                guard let id = data.current?.id else { return }
                Task { await model.toggleLike(songId: id) }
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
            previousTrack: {
                Task {
                    do { try await service.skipToPreviousTrack() } catch { toasts.showError("Не удалось переключить песню") }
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
    /// AVRoutePickerView встаёт кадром позже: его создание синхронно ходит в медиасервер и держало открытие плеера.
    @State private var showsRoutePicker = false

    private enum Sheet: String, Identifiable {
        case lyrics, queue, vibe
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: CassetteSpacing.s) {
            VolumeSection(contentColor: WaveColors.label, secondaryContentColor: WaveColors.secondary)
            HStack {
                tool("quote.bubble", label: "Текст песни") { sheet = .lyrics }
                Spacer()
                // Смена вайба из плеера: металл, пабный рок… сразу, без возврата на «Что включить?».
                if data.isWave, container != nil {
                    tool("square.grid.2x2", label: "Вайб") { sheet = .vibe }
                    Spacer()
                }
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
                Group {
                    if showsRoutePicker {
                        AirPlayRouteButton(tintColor: WaveColors.label)
                    } else {
                        Image(systemName: "airplay.audio")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(WaveColors.label)
                            .frame(width: CassetteHitTarget.minimum, height: CassetteHitTarget.minimum)
                    }
                }
                .cassetteHitTarget()
                .accessibilityLabel(Text(verbatim: "AirPlay"))
                Spacer()
                tool("list.bullet", label: "Очередь") { sheet = .queue }
                Spacer()
                PlayerTrackMenu(playerState: player, container: container,
                                whyThisTrack: data.isWave ? openCourse : nil, showsSmartShuffle: !data.isWave) {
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
        .task { showsRoutePicker = true }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .lyrics: WaveLyricsSheet(player: player, actions: actions)
                // Порядок волны задаёт сервер, у радио очереди нет: перемешивание и повтор только у остальных.
                case .queue: WaveQueueSheet(player: player, showsModes: !data.isWave && !player.isLiveStream)
                case .vibe: if let container { WaveVibeSheet(model: container.waveModel) }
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
    let actions: WaveActions

    @Environment(\.appContainer) private var container
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: LyricsViewModel?

    var body: some View {
        NavigationStack {
            Group {
                if let viewModel {
                    LyricsView(viewModel: viewModel, fadesAboveBar: true)
                        .padding(.horizontal, CassetteSpacing.m)
                } else {
                    ContentUnavailableView { Text(verbatim: "Текста нет") }
                }
            }
            .safeAreaPadding(.bottom, LyricsTransportBar.clearance)
            .overlay {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LyricsTransportBar(player: player, togglePlay: actions.togglePlay, skip: actions.skip) { t in
                        await container?.playerService.seek(to: t)
                        viewModel?.seekLanded()
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
            }
            .containerBackground(.clear, for: .navigation)
            .navigationTitle(Text(verbatim: player.currentTrack?.title ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { closeItem(dismiss) }
        }
        // «Не удалось переключить песню» видно над листом, а не под ним; внизу полоса, поэтому тост сверху.
        .preference(key: ToastAtTopKey.self, value: true)
        .toastOverlay()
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
    /// Шапка с режимами очереди над списком.
    var showsModes = false

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showsModes {
                    WaveQueueModes(player: player)
                }
                InlineQueueList(playerState: player, showsCurrent: true)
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

/// Шапка листа «Дальше», как в Apple Music: «Перемешать», «Повтор» (выкл, всё, одна песня) и «Потом волна».
/// Включённая кнопка залита. Состояние держит PlayerService.
private struct WaveQueueModes: View {
    let player: PlayerState

    @Environment(\.appContainer) private var container

    var body: some View {
        let service = container?.playerService
        WaveEqualRow(spacing: CassetteSpacing.m) {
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

        if player.isWaveAvailable {
            // С повтором очередь не кончается, волне идти не после чего.
            Toggle(isOn: Binding(get: { player.continuesWithWave }, set: { isOn in
                Task { await service?.setContinuesWithWave(isOn) }
            })) {
                Label { Text(verbatim: "Потом волна") } icon: { Image(systemName: "waveform") }
                    .font(.cassetteCellTitle)
                    .foregroundStyle(WaveColors.label)
            }
            .tint(CassetteColors.accent)
            .disabled(player.repeatMode != .off)
            .padding(.horizontal, CassetteSpacing.l)
            .padding(.vertical, CassetteSpacing.s)
        }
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
            .font(.cassetteCellTitle)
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

/// Кнопки поровну в ряд, если каждая влезает в свою долю целиком; иначе (крупный шрифт) друг под другом
/// во всю ширину. Подпись не режется многоточием ни в одном из видов.
private struct WaveEqualRow: Layout {
    var spacing: CGFloat

    private func fitsRow(width: CGFloat, subviews: Subviews) -> Bool {
        guard !subviews.isEmpty else { return true }
        let share = (width - spacing * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
        return subviews.allSatisfy { $0.sizeThatFits(.unspecified).width <= share }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? (ideal.map(\.width).max() ?? 0)
        if fitsRow(width: width, subviews: subviews) {
            let share = (width - spacing * CGFloat(max(0, subviews.count - 1))) / CGFloat(max(1, subviews.count))
            let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: share, height: nil)).height }.max() ?? 0
            return CGSize(width: width, height: height)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if fitsRow(width: bounds.width, subviews: subviews) {
            let share = (bounds.width - spacing * CGFloat(max(0, subviews.count - 1))) / CGFloat(max(1, subviews.count))
            for (i, subview) in subviews.enumerated() {
                let x = bounds.minX + CGFloat(i) * (share + spacing)
                subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                              proposal: ProposedViewSize(width: share, height: bounds.height))
            }
        } else {
            var y = bounds.minY
            for subview in subviews {
                let size = ProposedViewSize(width: bounds.width, height: nil)
                subview.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: size)
                y += subview.sizeThatFits(size).height + spacing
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
