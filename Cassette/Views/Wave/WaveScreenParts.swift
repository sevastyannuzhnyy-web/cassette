import SwiftUI

// Значения и действия экрана «Волна». WaveScreen собирает их из WaveModel и плеера; представления
// ниже знают только эти значения, поэтому превью и снимки кормят их фикстурами.

/// Что экран показывает: срез WaveModel.
struct WaveScreenData {
    var phase: WaveModel.Phase = .idle
    var map: WaveMap?
    var state: WaveState?
    var isAsking = false
    var draft: WavePoint?
    var isPlayingWave = false
    /// Звезда текущего трека из модели; nil (превью, фикстуры) = по последней реакции сессии.
    var likedCurrent: Bool?
    /// Трек, на котором стоит плеер, пока волна у него (WaveModel.playing); nil — голова очереди сервера.
    var playing: WaveTrack?
    /// Плеер играет не волну (альбом, поиск): его трек и следующие за ним. nil — экран волны.
    var playerQueue: [WaveTrack]?
    /// Подпись курса, которую ждём от сервера после стрелки или «Как обычно» (WaveModel.pendingCourse).
    var pendingCourse: String?
    /// Что заиграет следующим, пока волна играет (WaveModel.next).
    var next: WaveTrack?
    /// До включения сервер не ответил: курс не повернуть, пока не ответит (WaveModel.prepareFailed).
    var prepareFailed = false
    /// Волна в ошибке, Navidrome отвечает: рядом с «Повторить» «Перемешать медиатеку».
    var canShuffleLibrary = false
    /// Песни с «Не нравится» и повторы (WaveModel.hiddenOrRepeatIds): шапка, «Начну с …» и счётчик их не показывают,
    /// даже пока ответ сервера ещё со старой очередью.
    var hiddenIds: Set<String> = []
    /// У ⊘ долгим нажатием меню «Не в волну»; нет у своей песни (WaveModel.canHideCurrent).
    var canHideCurrent = false
    /// Ручки, ушедшие на сервер и ещё без ответа (WaveModel.pendingTune).
    var pendingTune: WaveTune?
    /// Свои фразы из «Скажи словами», свежая первой (WaveModel.recentAsks).
    var recentAsks: [String] = []

    /// Ползунки: ушедшее на сервер, иначе принятое. nil — сервер без ручек.
    var tune: WaveTune? { pendingTune ?? state?.tune }

    /// Экран волны: курс, «Не нравится», «почему». Иначе тот же плеер для любого источника.
    var isWave: Bool { playerQueue == nil }

    /// Очередь волны без песен с «Не нравится».
    var queue: [WaveTrack] {
        let queue = state?.queue ?? []
        return hiddenIds.isEmpty ? queue : queue.filter { !hiddenIds.contains($0.id) }
    }

    var current: WaveTrack? {
        if let playerQueue { return playerQueue.first }
        return WaveModel.current(queue: queue, playing: isPlayingWave ? playing : nil)
    }
    var upNext: [WaveTrack] {
        if let playerQueue { return Array(playerQueue.dropFirst()) }
        return WaveModel.upNext(queue: queue, after: current)
    }

    var isIdle: Bool { phase == .idle }
    var isLoading: Bool { phase == .loading }
    var isReady: Bool { phase == .ready }
    var failure: String? {
        if case .failed(let text) = phase { return text }
        return nil
    }

    /// Лайк текущего: последняя реакция сессии на этот трек.
    var isCurrentLiked: Bool {
        if let likedCurrent { return likedCurrent }
        guard let id = current?.id else { return false }
        return state?.history.last { $0.id == id }?.reaction == .liked
    }

    var course: WavePoint? { state.map { WavePoint(x: $0.course.x, y: $0.course.y) } }
    /// Точка на карте: во время тяги — где палец, иначе принятый курс.
    var shownCourse: WavePoint? { draft ?? course }

    /// Курс можно крутить: есть state и сервер отвечает. До старта карта уже работает.
    var canSteer: Bool { state != nil && (phase == .ready || phase == .idle) }

    func canNudge(_ dir: WaveNudge) -> Bool {
        guard canSteer, let course, let bounds = map?.bounds else { return false }
        return WaveMapLayout.canNudge(dir, from: course, bounds: bounds)
    }

    /// Трек очереди по id (для ответов Claude и подсветки на карте).
    func track(_ id: String) -> WaveTrack? {
        state?.queue.first { $0.id == id } ?? (current?.id == id ? current : nil)
    }
}

extension WaveScreenData {
    /// Плеер, когда играет не волна: трек под индексом плеера и всё после него. Транспорт работает
    /// как у волны (isPlayingWave: плеер стоит на показанном треке), курса и «Не нравится» нет.
    static func player(queue: [DisplayableSong], currentIndex: Int, liked: Bool) -> WaveScreenData {
        let tracks = queue.indices.contains(currentIndex) ? queue[currentIndex...].map(WaveTrack.init(song:)) : []
        return WaveScreenData(phase: .ready, isPlayingWave: !tracks.isEmpty, likedCurrent: liked,
                              playing: tracks.first, playerQueue: tracks)
    }
}

/// Действия экрана. Каждое зовёт ровно одну функцию модели или плеера.
struct WaveActions {
    var start: () -> Void = {}
    var retry: () -> Void = {}
    /// Волна недоступна, Navidrome жив: случайные песни медиатеки.
    var shuffleLibrary: () -> Void = {}
    var nudge: (WaveNudge) -> Void = { _ in }
    var setCourse: (WavePoint) -> Void = { _ in }
    var setDraft: (WavePoint?) -> Void = { _ in }
    var reset: () -> Void = {}
    var setTune: (WaveTune) -> Void = { _ in }
    /// True, если сервер принял вопрос.
    var ask: @MainActor (String) async -> Bool = { _ in false }
    /// Черновик поля «Скажи словами» (WaveModel.askDraft): живёт в модели, не в листе.
    var askDraft: Binding<String> = .constant("")
    var toggleLike: () -> Void = {}
    var dislike: () -> Void = {}
    /// «Не в волну» для играющей песни.
    var hide: (WaveHideKind) -> Void = { _ in }
    var skip: () -> Void = {}
    var previous: () -> Void = {}
    /// Свайп назад: всегда прошлый трек, без «после трёх секунд сначала» кнопки.
    var previousTrack: () -> Void = {}
    var togglePlay: () -> Void = {}
    var seek: (TimeInterval) -> Void = { _ in }
}

extension WaveActions {
    /// Отправляет вопрос из поля «Скажи словами». Поле пустеет после ответа сервера, если текст
    /// в нём с тех пор не меняли, и зовётся `answered` (экран снимает фокус, чтобы вместо подсказок
    /// к пустому полю был виден ответ); при ошибке текст остаётся, чтобы отправить ещё раз.
    @discardableResult
    func send(_ text: String, clearing field: Binding<String>,
              answered: @escaping @MainActor () -> Void = {}) -> Task<Void, Never> {
        let ask = ask
        return Task { @MainActor in
            guard await ask(text) else { return }
            if field.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) == text {
                field.wrappedValue = ""
                answered()
            }
        }
    }
}

/// Раскладка экрана: Mac (две колонки) или iPhone (колонка «сейчас играет»).
enum WaveScreenStyle {
    case wide
    case compact
}

/// Подсказки отрисовки для превью и снимков: обложки из фикстур и статичный кадр без входных анимаций.
struct WaveRenderHints {
    var covers: [String: PlatformImage] = [:]
    var isStatic = false
}

extension EnvironmentValues {
    @Entry var waveRenderHints = WaveRenderHints()
    /// iPhone: открыть лист «Курс волны» (ставит MainTabView). nil — листа нет (превью, снимки).
    @Entry var openWaveCourse: (() -> Void)? = nil
    /// iPhone: открыть полный плеер с вкладки «Волна» (ставит MainTabView). nil — плеера нет (превью, снимки).
    @Entry var openFullPlayer: WaveFullPlayerLink? = nil
}

/// Полный плеер с вкладки «Волна»: как открыть и откуда растёт его zoom-переход.
struct WaveFullPlayerLink {
    let open: () -> Void
    let zoomID: String
    let zoom: Namespace.ID
}

// MARK: - Цвета и размеры

enum WaveColors {
    /// Текст и главное действие (системный label тёмной темы).
    static let label = Color(red: 245 / 255, green: 245 / 255, blue: 247 / 255)
    /// Вторичный текст (secondaryLabel тёмной темы).
    static let secondary = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.64)
    static let tertiary = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.42)
    /// Ошибка (systemRed тёмной темы).
    static let failure = Color(red: 1, green: 69 / 255, blue: 58 / 255)
    /// Тёмный глиф на светлой кнопке play.
    static let onLabel = Color(white: 0.08)
    static let fill = Color.white.opacity(0.08)
    static let fillHover = Color.white.opacity(0.12)
}

enum WaveMetrics {
    static let coverMax: CGFloat = 440
    static let coverMin: CGFloat = 220
    static let columnGap: CGFloat = 48
    static let macTitleSizes: [CGFloat] = [96, 88, 80, 72, 64, 56, 48, 42, 38, 34]
    static let macTitleMaxHeight: CGFloat = 136
    static let phoneTitleSizes: [CGFloat] = [40, 36, 32, 28, 24]
    static let phoneTitleMaxHeight: CGFloat = 80
    static let titleLineAdvance: CGFloat = 0.98
    static let transportHeight: CGFloat = 64
    static let playSize: CGFloat = 64
    static let buttonSize: CGFloat = 48
    static let sayHeight: CGFloat = 118
    static let askHeight: CGFloat = 48
    static let sendSize: CGFloat = 36
    static let macCoverRadius: CGFloat = 14
    static let phoneCoverRadius: CGFloat = 16
    static let progressHeight: CGFloat = 6
    static let badge: CGFloat = 18
    static let accessoryCover: CGFloat = 36
    static let accessoryButton: CGFloat = 40
    /// Кнопки-капсулы в строке курса: «Как обычно», «Перемешать медиатеку», «Повторить».
    static let chipHeight: CGFloat = 26
    static let chipPadding: CGFloat = 13
    /// iPhone и iPad: громкость и ряд инструментов под кнопками (WavePlayerTools): отступ 4, громкость 32, 8, ряд 44.
    static let phoneToolsHeight: CGFloat = 88
}

// MARK: - Обложка

/// Обложка экрана волны: CoverArtCard из кэша Cassette; в превью и снимках — картинка фикстуры.
struct WaveCover: View {
    let id: String
    let size: CGFloat
    var cornerRadius: CGFloat = CassetteCornerRadius.s
    var tier: ArtworkTier? = nil

    @Environment(\.waveRenderHints) private var hints

    var body: some View {
        if let image = hints.covers[id] {
            Image(platformImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        } else {
            CoverArtCard(id: id, size: size, tier: tier, cornerRadius: cornerRadius, placeholderSystemImage: "waveform")
        }
    }
}

extension WaveTrack {
    var coverId: String { coverArt ?? albumId }
    var firstArtist: String { artist.components(separatedBy: ", ").first ?? artist }
}

// MARK: - Стекло

extension View {
    /// Liquid Glass капсулой на плавающих кнопках волны (без .interactive(), как во всём проекте).
    @ViewBuilder
    func waveGlassCapsule() -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.ultraThinMaterial, in: Capsule())
        }
    }

    @ViewBuilder
    func waveGlassCircle() -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            glassEffect(.regular, in: .circle)
        } else {
            background(.ultraThinMaterial, in: Circle())
        }
    }
}

/// Маленький спиннер рядом с текстом. На iOS системный спиннер не меньше 20 pt и не сжимается
/// до `.mini`: здесь он вписан в квадрат `size`, чтобы не вылезать за колонку и строку.
struct WaveSpinner: View {
    var size: CGFloat = 16

    var body: some View {
        #if os(iOS)
        ProgressView()
            .tint(WaveColors.label)
            .scaleEffect(size / 20)
            .frame(width: size, height: size)
        #else
        ProgressView().controlSize(.mini).tint(WaveColors.label)
        #endif
    }
}

/// Кнопки на стекле в одном контейнере, чтобы стекло сливалось, как в системе.
struct WaveGlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            GlassEffectContainer { content }
        } else {
            content
        }
    }
}

// MARK: - Движение

enum WaveMotion {
    /// Вход: пружина без перелёта.
    static let enter = Animation.spring(duration: 0.42, bounce: 0)
    /// Уход.
    static let leave = Animation.smooth(duration: 0.2)
    /// Точка курса и зона.
    static let move = Animation.spring(duration: 0.56, bounce: 0)
    /// Текущая обложка переезжает по карте.
    static let nowMove = Animation.spring(duration: 0.6, bounce: 0)
    /// Комната перетекает в новый цвет.
    static let room = Animation.easeInOut(duration: 0.7)
    /// Reduce motion: короткий кроссфейд вместо пролётов.
    static let reduced = Animation.easeInOut(duration: 0.15)

    static func pick(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reduced : animation
    }

    /// Смена на месте: старое гаснет, потом проявляется новое, чтобы строки не наезжали друг на друга.
    static func swap(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(insertion: .opacity.animation(swapIn(reduceMotion: reduceMotion)),
                    removal: .opacity.animation(swapOut(reduceMotion: reduceMotion)))
    }

    /// Уход старого при смене на месте.
    static func swapOut(reduceMotion: Bool) -> Animation {
        reduceMotion ? reduced : .easeOut(duration: 0.12)
    }

    /// Появление нового: после того, как старое погасло.
    static func swapIn(reduceMotion: Bool) -> Animation {
        (reduceMotion ? reduced : leave).delay(reduceMotion ? 0.15 : 0.12)
    }
}

/// Слово появляется с задержкой по индексу (название по словам, ответ Claude).
struct WaveWordEntrance: ViewModifier {
    let index: Int
    let stride: Double
    let rise: CGFloat
    let delay: Double
    /// false: слово стоит сразу, без проявления.
    var enabled = true

    @Environment(\.waveRenderHints) private var hints
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        let visible = shown || hints.isStatic || !enabled
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : rise)
            .onAppear {
                guard !shown else { return }
                let animation = reduceMotion
                    ? WaveMotion.reduced
                    : Animation.spring(duration: 0.46, bounce: 0).delay(delay + Double(index) * stride)
                withAnimation(animation) { shown = true }
            }
    }
}

// MARK: - Поток слов

/// Раскладка слов строками: переносит только между словами, умеет выравнивать строки
/// (text-wrap: balance) и держать плотный шаг строк для крупного названия.
struct WaveWordFlow: Layout {
    var spacing: CGFloat
    /// Шаг строк; nil = высота слова + `lineSpacing`.
    var lineAdvance: CGFloat? = nil
    var lineSpacing: CGFloat = 0
    var balanced = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let maxWidth = proposal.width ?? .infinity
        let lines = WaveText.lineBreaks(widths: sizes.map(\.width), space: spacing, maxWidth: maxWidth, balanced: balanced).lines
        let wordHeight = sizes.map(\.height).max() ?? 0
        let advance = lineAdvance ?? (wordHeight + lineSpacing)
        let height = lines.isEmpty ? 0 : CGFloat(lines.count - 1) * advance + (lineAdvance ?? wordHeight)
        let widest = lines.map { line in
            line.reduce(CGFloat(0)) { $0 + sizes[$1].width } + CGFloat(max(0, line.count - 1)) * spacing
        }.max() ?? 0
        return CGSize(width: proposal.width.map { min($0, widest) } ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let lines = WaveText.lineBreaks(widths: sizes.map(\.width), space: spacing, maxWidth: bounds.width, balanced: balanced).lines
        let wordHeight = sizes.map(\.height).max() ?? 0
        let advance = lineAdvance ?? (wordHeight + lineSpacing)
        // При плотном шаге слово выше строки: центрируем его по строке, лишнее уходит поровну вверх и вниз.
        let shift = lineAdvance.map { (wordHeight - $0) / 2 } ?? 0
        for (row, line) in lines.enumerated() {
            var x = bounds.minX
            let y = bounds.minY + CGFloat(row) * advance - shift
            for i in line {
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(sizes[i]))
                x += sizes[i].width + spacing
            }
        }
    }
}

/// Размер названия: самый крупный из `sizes`, при котором оно влезает целиком в `maxWidth`×`maxHeight`
/// без разрыва слов. Ширины слов меряются системным шрифтом Expanded.
enum WaveTitleFit {
    static func size(for text: String, sizes: [CGFloat], maxWidth: CGFloat, maxHeight: CGFloat) -> CGFloat {
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty, maxWidth > 0 else { return sizes.last ?? 34 }
        let reference: CGFloat = 100
        let widths = words.map { measure($0, size: reference) }
        let space = measure(" ", size: reference)
        for s in sizes {
            let k = s / reference
            let result = WaveText.lineBreaks(widths: widths.map { $0 * k }, space: space * k, maxWidth: maxWidth, balanced: false)
            let height = CGFloat(result.lines.count) * s * WaveMetrics.titleLineAdvance
            if !result.overflow, height <= maxHeight + 0.5 { return s }
        }
        // Не влезло и мельчайшим: самое длинное слово всё равно не шире колонки, слова не режутся.
        return min(sizes.last ?? 34, reference * maxWidth / max(widths.max() ?? 1, 1))
    }

    static func measure(_ text: String, size: CGFloat) -> CGFloat {
        #if os(macOS)
        let font = NSFont.systemFont(ofSize: size, weight: .heavy, width: .expanded)
        #else
        let font = UIFont.systemFont(ofSize: size, weight: .heavy, width: .expanded)
        #endif
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

/// Текст словами: жирные ссылки на треки подсвечивают их обложки на карте при наведении.
struct WaveRichText: View {
    let words: [[WaveText.Piece]]
    let font: Font
    var color: Color = WaveColors.label
    /// Цвет ссылок на треки; nil = как текст.
    var refColor: Color? = nil
    var lineHeight: CGFloat
    /// Слова проявляются по одному (ответ Claude).
    var animateWords = false
    var onHoverRef: (String?) -> Void = { _ in }

    var body: some View {
        WaveWordFlow(spacing: 4.5, lineAdvance: lineHeight) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                wordView(word)
                    .modifier(WaveWordEntrance(index: index, stride: 0.022, rise: 0, delay: 0,
                                               enabled: animateWords))
            }
        }
    }

    private func wordView(_ word: [WaveText.Piece]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(word.enumerated()), id: \.offset) { _, piece in
                Text(verbatim: piece.text)
                    .font(font)
                    .fontWeight(piece.ref == nil ? nil : .semibold)
                    .foregroundStyle(piece.ref == nil ? color : (refColor ?? color))
                    .onHover { inside in
                        guard let ref = piece.ref else { return }
                        onHoverRef(inside ? ref : nil)
                    }
            }
        }
        .fixedSize()
    }
}
