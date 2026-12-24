import SwiftUI

// Левая колонка волны (на iPhone — весь экран): обложка, название, прогресс, строка управления.

/// Крупная обложка: при смене трека старая уезжает влево, новая входит справа.
struct WaveHeroCover: View {
    let coverId: String?
    let size: CGFloat
    let cornerRadius: CGFloat
    /// Приглушение: подгрузка гасит обложку, ошибка ещё и обесцвечивает.
    var dim: Dim = .none

    enum Dim { case none, loading, failed }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let coverId {
                WaveCover(id: coverId, size: size, cornerRadius: cornerRadius, tier: .hero)
                    .id(coverId)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .modifier(active: CoverSlide(x: 44), identity: CoverSlide(x: 0)).animation(WaveMotion.enter),
                        removal: .modifier(active: CoverSlide(x: -36), identity: CoverSlide(x: 0)).animation(WaveMotion.leave)
                    ))
            } else {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color.white.opacity(0.06))
                    .overlay {
                        Image(systemName: "waveform")
                            .font(.system(size: size * 0.22, weight: .light))
                            .foregroundStyle(WaveColors.tertiary)
                    }
                    .frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
        .saturation(dim == .failed ? 0.15 : 1)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.black.opacity(dim == .loading ? 0.5 : dim == .failed ? 0.38 : 0))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
        .shadow(color: .black.opacity(0.5), radius: 30, y: 28)
        .animation(.easeInOut(duration: 0.4), value: dim)
        .animation(reduceMotion ? WaveMotion.reduced : WaveMotion.enter, value: coverId)
        .accessibilityHidden(true)
    }

    private struct CoverSlide: ViewModifier {
        let x: CGFloat
        func body(content: Content) -> some View {
            content
                .offset(x: x)
                .scaleEffect(x == 0 ? 1 : 0.97)
                .opacity(x == 0 ? 1 : 0)
        }
    }
}

/// Название трека SF Pro Expanded целиком: размер подобран, слова входят по одному.
struct WaveTitleBlock: View {
    let title: String
    let key: String
    let width: CGFloat
    let sizes: [CGFloat]
    let maxHeight: CGFloat
    var showsTail = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Песня, с которой блок появился (открытие плеера, возврат на экран): её слова стоят сразу.
    /// Слова входят по одному только на смене песни.
    @State private var appearedKey: String?

    init(title: String, key: String, width: CGFloat, sizes: [CGFloat], maxHeight: CGFloat, showsTail: Bool = true) {
        self.title = title
        self.key = key
        self.width = width
        self.sizes = sizes
        self.maxHeight = maxHeight
        self.showsTail = showsTail
        _appearedKey = State(initialValue: key)
    }

    var body: some View {
        let parts = showsTail ? WaveText.splitTitle(title) : (main: title, tail: nil)
        let size = WaveTitleFit.size(for: parts.main, sizes: sizes, maxWidth: width, maxHeight: maxHeight)
        VStack(alignment: .leading, spacing: CassetteSpacing.s) {
            ZStack(alignment: .topLeading) {
                WaveWordFlow(spacing: size * 0.26, lineAdvance: size * WaveMetrics.titleLineAdvance, balanced: true) {
                    ForEach(Array(parts.main.split(separator: " ").enumerated()), id: \.offset) { index, word in
                        Text(verbatim: String(word))
                            .font(.cassetteWaveTitle(size: size))
                            .foregroundStyle(WaveColors.label)
                            .fixedSize()
                            .modifier(WaveWordEntrance(index: index, stride: 0.038, rise: size * 0.32, delay: 0.08,
                                                       enabled: key != appearedKey))
                    }
                }
                .frame(width: width, alignment: .leading)
                .id(key)
                .transition(WaveMotion.swap(reduceMotion: reduceMotion))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityAddTraits(.isHeader)
            // Вернулись к песне, с которой открылись: она тоже входит, как любая смена.
            .onChange(of: key) { appearedKey = nil }

            if let tail = parts.tail {
                Text(verbatim: tail)
                    .font(.cassetteWaveLabel)
                    .foregroundStyle(WaveColors.secondary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Прогресс и время. Позицию читает из PlayerState здесь, чтобы раз в полсекунды
/// перерисовывалась только эта строка, а не карта.
struct WaveProgressRow: View {
    let player: PlayerState?
    /// Волна играет этот трек: иначе позиция плеера к нему не относится.
    let isLive: Bool
    let fallbackDuration: TimeInterval
    let accent: Color
    var enabled = true
    let onSeek: (TimeInterval) -> Void

    @State private var isScrubbing = false
    @State private var scrubPosition: TimeInterval = 0

    var body: some View {
        let duration = isLive ? max(player?.duration ?? 0, 0) : fallbackDuration
        let position = isLive ? (player?.position ?? 0) : 0
        let total = max(1, duration > 0 ? duration : fallbackDuration)
        VStack(spacing: CassetteSpacing.s) {
            ProgressSlider(
                value: Binding(
                    get: { isScrubbing ? scrubPosition : position },
                    set: { scrubPosition = $0 }
                ),
                total: total,
                onEditingChanged: { editing in
                    if editing { scrubPosition = position }
                    isScrubbing = editing
                    if !editing { onSeek(scrubPosition) }
                },
                trackColor: Color.white.opacity(0.16),
                fillColor: accent,
                height: 16,
                trackHeight: WaveMetrics.progressHeight,
                // Палец берёт ползунок и за строку времени под ним: 16 + 28 = 44.
                hitOutsetBelow: 28
            )
            .disabled(!enabled || !isLive)
            HStack {
                Text(verbatim: Self.format(isScrubbing ? scrubPosition : position))
                Spacer()
                Text(verbatim: Self.format(duration > 0 ? duration : fallbackDuration))
            }
            .font(.cassetteWaveTime)
            .foregroundStyle(WaveColors.secondary)
            .allowsHitTesting(false)
        }
        // Ждём звук: прогресс стоит, поэтому тускнеет, а не притворяется играющим.
        .opacity(isLive && player?.isBuffering == true ? 0.4 : 1)
        .animation(.easeInOut(duration: 0.2), value: isLive && player?.isBuffering == true)
    }

    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded(.down)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Строка управления: не нравится (только у волны), назад, play, дальше, лайк. Стоит на одном месте в любом состоянии.
struct WaveTransportControls: View {
    let data: WaveScreenData
    let actions: WaveActions
    let player: PlayerState?
    let accent: Color
    var compact = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let failed = data.failure != nil
        let ready = data.isReady && data.current != nil
        HStack {
            if data.isWave {
                dislikeButton(enabled: ready)
            } else {
                // Не волна: «Не нравится» некуда слать, место остаётся, чтобы play стоял по центру.
                Color.clear.frame(width: WaveMetrics.buttonSize, height: WaveMetrics.buttonSize)
                    .accessibilityHidden(true)
            }
            Spacer()
            iconButton("backward.fill", label: "Назад", enabled: ready && data.isPlayingWave, size: 22,
                       hint: notPlayingHint, action: actions.previous)
            Spacer()
            playButton(enabled: (ready || failed) && data.current != nil)
            Spacer()
            // Волна не играет (ушли в альбом): переключать нечего, вернуться в волну кнопкой play.
            iconButton("forward.fill", label: "Дальше", enabled: ready && data.isPlayingWave, size: 22,
                       hint: notPlayingHint, action: actions.skip)
            Spacer()
            // Без сервера лайк не дойдёт до волны: как и «Не нравится», ждёт ответа сервера.
            likeButton(enabled: ready)
        }
        .padding(.horizontal, compact ? 0 : CassetteSpacing.s)
        .frame(height: WaveMetrics.transportHeight)
    }

    /// Подсказка выключенным «Назад» и «Дальше», пока играет не волна.
    private var notPlayingHint: String? {
        data.isReady && data.current != nil && !data.isPlayingWave ? "Волна не играет" : nil
    }

    /// ⊘: тап — «Не нравится», долгое нажатие (на Mac правый клик) — меню «Не в волну». У своей песни меню нет.
    @ViewBuilder
    private func dislikeButton(enabled: Bool) -> some View {
        if enabled, data.canHideCurrent {
            #if os(iOS)
            Menu {
                dislikeMenu
            } label: {
                iconLabel("nosign")
            } primaryAction: {
                actions.dislike()
            }
            .menuStyle(.button)
            .buttonStyle(WaveRoundButtonStyle())
            .menuIndicator(.hidden)
            .menuOrder(.fixed)
            .accessibilityLabel(Text(verbatim: "Не нравится"))
            .help(Text(verbatim: "Не нравится"))
            #else
            iconButton("nosign", label: "Не нравится", enabled: true, action: actions.dislike)
                .contextMenu { dislikeMenu }
            #endif
        } else {
            iconButton("nosign", label: "Не нравится", enabled: enabled, action: actions.dislike)
        }
    }

    @ViewBuilder
    private var dislikeMenu: some View {
        Section {
            WaveHideMenuItems(hide: actions.hide)
        } header: {
            Text(verbatim: "Не в волну")
        }
        Section {
            // Вторая строка вне Label: так меню показывает её подписью под пунктом.
            Button(action: actions.dislike) {
                Label { Text(verbatim: "Не нравится") } icon: { Image(systemName: "nosign") }
                Text(verbatim: "Убирает файл с сервера")
            }
        }
    }

    private func iconLabel(_ symbol: String, size: CGFloat = 23) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(WaveColors.label)
            .frame(width: WaveMetrics.buttonSize, height: WaveMetrics.buttonSize)
            .contentShape(Circle())
    }

    private func iconButton(_ symbol: String, label: String, enabled: Bool, size: CGFloat = 23,
                            hint: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            iconLabel(symbol, size: size)
        }
        .buttonStyle(WaveRoundButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityHint(Text(verbatim: hint ?? ""))
        .help(Text(verbatim: hint ?? label))
    }

    private func playButton(enabled: Bool) -> some View {
        let isPlaying = data.isPlayingWave && player?.playbackState == .playing
        let isBuffering = data.isLoading || (data.isPlayingWave && player?.playbackState == .loading)
        // Waiting for sound (PlayerState.isBuffering): the same spinner, but a tap still pauses.
        let isWaiting = isBuffering || (data.isPlayingWave && player?.isBuffering == true)
        return Button {
            if data.isPlayingWave { actions.togglePlay() } else { actions.start() }
        } label: {
            ZStack {
                Circle().fill(WaveColors.label)
                if isWaiting {
                    ProgressView()
                        .controlSize(.regular)
                        .tint(WaveColors.onLabel)
                } else {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(WaveColors.onLabel)
                        .offset(x: isPlaying ? 0 : 1.5)
                }
            }
            .frame(width: WaveMetrics.playSize, height: WaveMetrics.playSize)
            .contentShape(Circle())
        }
        .buttonStyle(WavePressStyle())
        .disabled(!enabled || data.isLoading)
        // Играть нечего (очередь пуста, сервер не ответил): гаснет, как остальные кнопки ряда.
        .opacity(enabled || isBuffering ? 1 : 0.35)
        .accessibilityLabel(Text(verbatim: isPlaying ? "Пауза" : "Играть"))
        .accessibilityValue(Text(verbatim: isWaiting ? "Загружается" : ""))
    }

    private func likeButton(enabled: Bool) -> some View {
        let liked = data.isCurrentLiked
        return Button(action: actions.toggleLike) {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(liked ? accent : WaveColors.label)
                .symbolEffect(.bounce, value: liked && !reduceMotion)
                .frame(width: WaveMetrics.buttonSize, height: WaveMetrics.buttonSize)
                .contentShape(Circle())
        }
        .buttonStyle(WaveRoundButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(Text(verbatim: liked ? "Убрать из любимого" : "Добавить в любимое"))
        .help(Text(verbatim: liked ? "Убрать из любимого" : "Добавить в любимое"))
    }
}

/// «Включить волну» на месте строки управления: то же место, та же высота.
struct WaveStartButton: View {
    var title = "Включить волну"
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: CassetteSpacing.s) {
                Image(systemName: "play.fill")
                    .font(.system(size: 17, weight: .semibold))
                Text(verbatim: title)
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(WaveColors.onLabel)
            .frame(maxWidth: .infinity)
            .frame(height: WaveMetrics.transportHeight)
            .background(WaveColors.label, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(WavePressStyle())
        .disabled(!enabled)
        .keyboardShortcut(.defaultAction)
    }
}

/// iPhone: «Включить волну» системной кнопкой: Liquid Glass в тон обложки, системные высота и нажатие.
/// Тон светлый (акцент комнаты), поэтому подпись тёмная, как у белой кнопки play.
struct WavePhoneStartButton: View {
    var title = "Включить волну"
    let tint: Color
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Label { Text(verbatim: title) } icon: { Image(systemName: "play.fill") }
                .fontWeight(.semibold)
                .foregroundStyle(WaveColors.onLabel)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .tint(tint)
        .controlSize(.extraLarge)
        if #available(iOS 26.0, macOS 26.0, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }
}

/// Пункты «Не в волну»: меню ⊘ в плеере и подменю строки «Что включить?».
struct WaveHideMenuItems: View {
    let hide: (WaveHideKind) -> Void

    var body: some View {
        Button { hide(.song) } label: { Label { Text(verbatim: "Эту песню") } icon: { Image(systemName: "music.note") } }
        Button { hide(.artist) } label: { Label { Text(verbatim: "Этого исполнителя") } icon: { Image(systemName: "person") } }
        Button { hide(.artistWeek) } label: {
            Label { Text(verbatim: "Исполнителя на неделю") } icon: { Image(systemName: "clock") }
        }
    }
}

/// Круглая кнопка без фона: подсветка при наведении и нажатии.
struct WaveRoundButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle().fill(Color.white.opacity(configuration.isPressed ? 0.14 : hovering ? 0.09 : 0))
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
            .onHover { hovering = $0 }
    }
}

/// Залитая кнопка: чуть темнеет при нажатии.
struct WavePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.12 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}
