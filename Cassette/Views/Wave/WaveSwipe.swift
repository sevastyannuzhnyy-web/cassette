import SwiftUI

// iPhone: обложка листается пальцем (влево следующий трек, вправо предыдущий) и колонка
// «сейчас играет», где обложка занимает всю высоту, оставшуюся от текста и кнопок.

/// Решения жеста обложки: чистые функции, чтобы их проверяли тесты.
enum WaveSwipe {
    enum Outcome: Equatable { case next, previous, cancel }

    /// Что сделает «Назад» (PlayerService.skipToPrevious): после трёх секунд трек начинается заново,
    /// раньше уходит на предыдущий трек очереди, на первом треке нечего делать.
    enum Back: Equatable { case none, restart, track }

    /// Порог «Назад» в PlayerService.skipToPrevious.
    static let restartAfter: TimeInterval = 3
    /// Доля ширины обложки, после которой отпущенная обложка уезжает.
    static let distanceShare: CGFloat = 0.3
    /// Скорость броска, pt/s: быстрый короткий жест тоже листает.
    static let flingSpeed: CGFloat = 450
    /// Короче этого бросок не считается, чтобы дрожь пальца не листала.
    static let flingMinDistance: CGFloat = 16
    /// Жест горизонтальный, если отклонение от горизонтали меньше ~40°.
    static let horizontalSlope: CGFloat = 0.84

    static func back(isActive: Bool, hasPreviousTrack: Bool, position: TimeInterval) -> Back {
        guard isActive else { return .none }
        if position >= restartAfter { return .restart }
        return hasPreviousTrack ? .track : .none
    }

    /// Первое смещение пальца решает, чей жест: горизонтальный наш, вертикальный не трогаем.
    static func isHorizontal(_ t: CGSize) -> Bool {
        abs(t.width) > 0 && abs(t.height) <= abs(t.width) * horizontalSlope
    }

    /// Чей жест, по смещению пальца; nil — пока не решено. UIKit-пан (HorizontalPan) присылает первое
    /// событие с нулевым смещением: по нему направление не решается, иначе весь свайп считался вертикальным.
    static func direction(_ t: CGSize) -> Bool? {
        t == .zero ? nil : isHorizontal(t)
    }

    /// Сопротивление, когда листать некуда: чем дальше тянешь, тем меньше двигается, не больше `limit`.
    static func rubber(_ x: CGFloat, limit: CGFloat) -> CGFloat {
        guard limit > 0 else { return 0 }
        let pulled = (1 - 1 / (abs(x) * 0.55 / limit + 1)) * limit
        return x < 0 ? -pulled : pulled
    }

    /// Смещение обложки за пальцем: к соседу свободно, в пустую сторону с сопротивлением.
    static func offset(translation x: CGFloat, hasNext: Bool, hasPrevious: Bool, width: CGFloat) -> CGFloat {
        let free = x < 0 ? hasNext : hasPrevious
        return free ? x : rubber(x, limit: width * 0.25)
    }

    /// Отпускание: дальше порога или быстрым броском в ту же сторону листает, иначе обложка возвращается.
    static func outcome(translation x: CGFloat, velocity v: CGFloat, width: CGFloat,
                        canNext: Bool, canPrevious: Bool) -> Outcome {
        let far = abs(x) >= width * distanceShare
        let flung = abs(v) >= flingSpeed && abs(x) >= flingMinDistance && (v < 0) == (x < 0)
        // Бросок назад перебивает дальнее смещение: палец передумал.
        let reversed = abs(v) >= flingSpeed && (v < 0) != (x < 0)
        guard (far || flung), !reversed else { return .cancel }
        if x < 0 { return canNext ? .next : .cancel }
        return canPrevious ? .previous : .cancel
    }

    /// Расстояние между соседними обложками: сосед в покое целиком за краем экрана (`margin` — поле
    /// колонки до края), и узкая обложка на маленьком iPhone не выглядывает сбоку.
    static func step(cover: CGFloat, column: CGFloat, margin: CGFloat) -> CGFloat {
        (column + cover) / 2 + margin
    }
}

/// Раскладка колонки iPhone: обложка во всю высоту, которую не заняли текст и кнопки, но не шире колонки.
/// Если упёрлась в ширину, остаток делится на три: над обложкой, под ней и над прогрессом, чтобы
/// не собирался одной дырой.
enum WavePhoneLayout {
    struct Plan: Equatable {
        var cover: CGFloat
        var top: CGFloat
        var coverGap: CGFloat
        var bottomGap: CGFloat
    }

    static let top: CGFloat = 6
    static let coverGap: CGFloat = 18
    static let bottomGap: CGFloat = 6
    static let minCover: CGFloat = 160
    /// Крупный шрифт специальных возможностей: текст, ошибка с кнопками и строка «сейчас играет»
    /// не помещаются под обложкой в 160, и низ колонки уезжал под плашку «Курс».
    static let accessibilityMinCover: CGFloat = 96

    static func plan(height: CGFloat, width: CGFloat, info: CGFloat, bottom: CGFloat,
                     minCover: CGFloat = minCover) -> Plan {
        let room = height - top - coverGap - bottomGap - info - bottom
        let cover = max(minCover, min(width, room))
        let extra = max(0, room - cover) / 3
        return Plan(cover: cover, top: top + extra, coverGap: coverGap + extra, bottomGap: bottomGap + extra)
    }
}

/// Колонка iPhone: обложка, текст, прогресс с кнопками и скрытая строка прогресса для замера.
/// Размер обложки по `WavePhoneLayout`. Место под игру (прогресс, кнопки, инструменты) держится
/// в любом состоянии, поэтому при старте волны обложка не прыгает. Меряет только своих детей
/// и ничего не пишет в состояние.
struct WavePhoneStack: Layout {
    /// Вместо прогресса и кнопок «Включить волну»: встаёт на место строки кнопок, где при игре play.
    var holdsStart = false
    /// Громкость и ряд инструментов под кнопками при игре.
    var toolsHeight: CGFloat = 0
    var minCover: CGFloat = WavePhoneLayout.minCover

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 4 else { return }
        let width = bounds.width
        let free = ProposedViewSize(width: width, height: nil)
        let info = subviews[1].sizeThatFits(free).height
        let progress = subviews[3].sizeThatFits(free).height
        let playing = progress + WaveMetrics.transportHeight + toolsHeight
        let bottom = max(subviews[2].sizeThatFits(free).height, playing)
        let plan = WavePhoneLayout.plan(height: bounds.height, width: width, info: info, bottom: bottom,
                                       minCover: minCover)
        var y = bounds.minY + plan.top
        subviews[0].place(at: CGPoint(x: bounds.midX, y: y), anchor: .top,
                          proposal: ProposedViewSize(width: plan.cover, height: plan.cover))
        y += plan.cover + plan.coverGap
        subviews[1].place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: free)
        y += info + plan.bottomGap
        subviews[3].place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: free)
        if holdsStart {
            let row = y + progress + WaveMetrics.transportHeight / 2
            subviews[2].place(at: CGPoint(x: bounds.minX, y: row), anchor: .leading, proposal: free)
        } else {
            subviews[2].place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: free)
        }
    }
}

/// Обложка iPhone, которую листают пальцем. Соседние обложки стоят за краями экрана и въезжают
/// вслед за пальцем; «Дальше» и «Назад» те же, что у кнопок строки управления.
struct WaveSwipeCover: View {
    let data: WaveScreenData
    let actions: WaveActions
    let player: PlayerState?
    let size: CGFloat
    /// Ширина колонки и поле до края экрана: соседи в покое за краем.
    let column: CGFloat
    let margin: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Смещение ленты за пальцем.
    @State private var drag: CGFloat = 0
    /// Жест признан горизонтальным (nil — ещё не решено, false — вертикальный, не наш).
    @State private var horizontal: Bool?
    /// Что сделает «Назад», замерено в начале жеста (позицию трека в body не читаем: перерисовка раз в 0,5 с).
    @State private var back: WaveSwipe.Back = .none
    /// Трек, на который уже перелистнули, пока волна не прислала его как текущий.
    @State private var pinned: String?
    /// Обложка, которую только что перелистнули влево: видна, пока не уехала за край, даже если плеер уже догнал.
    @State private var leaving: String?
    @State private var haptic = 0
    @GestureState private var touching = false

    fileprivate struct Item: Equatable {
        let key: String
        let trackId: String
        let coverId: String
    }

    var body: some View {
        let strip = self.strip
        let center = centerIndex(strip)
        let step = WaveSwipe.step(cover: size, column: column, margin: margin)
        ZStack {
            ForEach(Array(strip.items.enumerated()), id: \.element.key) { index, item in
                let slot = index - center
                if abs(slot) <= 1, slot == 0 || (!reduceMotion && showsNeighbor(slot, item: item)) {
                    WaveCover(id: item.coverId, size: size, cornerRadius: WaveMetrics.phoneCoverRadius, tier: .hero)
                        .shadow(color: .black.opacity(slot == 0 ? 0.25 : 0), radius: 3, y: 2)
                        .shadow(color: .black.opacity(slot == 0 ? 0.5 : 0), radius: 30, y: 28)
                        .offset(x: CGFloat(slot) * step + (reduceMotion ? 0 : drag))
                        .transition(.opacity)
                }
            }
        }
        .frame(width: size, height: size)
        .saturation(dim == .failed ? 0.15 : 1)
        .overlay {
            RoundedRectangle(cornerRadius: WaveMetrics.phoneCoverRadius)
                .fill(Color.black.opacity(dim == .loading ? 0.5 : dim == .failed ? 0.38 : 0))
                .offset(x: reduceMotion ? 0 : drag)
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.4), value: dim)
        .animation(reduceMotion ? WaveMotion.reduced : WaveMotion.enter, value: strip.items[safe: center]?.key)
        .contentShape(Rectangle())
        .modifier(CoverPan(cover: self, strip: strip, center: center))
        .onChange(of: touching) { _, isTouching in
            // Жест сорвался без onEnded (лист поверх, звонок): обложка возвращается.
            guard !isTouching else { return }
            DispatchQueue.main.async {
                guard !touching, horizontal != nil else { return }
                horizontal = nil
                withAnimation(WaveMotion.enter) { drag = 0 }
            }
        }
        .onChange(of: data.current?.id) { _, id in
            // Волна догнала перелистывание: та же обложка остаётся на месте.
            guard pinned != nil else { return }
            var t = Transaction()
            t.disablesAnimations = id == pinned
            withTransaction(t) { pinned = nil }
        }
        .onChange(of: isActive) { _, active in
            if !active, pinned != nil { withAnimation(WaveMotion.enter) { pinned = nil } }
        }
        .task(id: pinned) {
            // Волна не прислала новый трек (ошибка плеера или сети): обложка возвращается к текущему.
            guard pinned != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(WaveMotion.enter) { pinned = nil }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: haptic)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "Обложка"))
        .accessibilityValue(Text(verbatim: data.current.map { "\($0.title), \($0.artist)" } ?? ""))
        .accessibilityActions {
            if canNext {
                Button { commit(.next) } label: { Text(verbatim: "Следующая песня") }
            }
            if isActive {
                Button { commit(.previous) } label: { Text(verbatim: "Предыдущая песня") }
            }
        }
    }

    // MARK: Лента

    private var dim: WaveHeroCover.Dim {
        data.failure != nil ? .failed : data.isLoading ? .loading : .none
    }

    /// Листать можно тогда же, когда работают «Назад» и «Дальше».
    private var isActive: Bool { data.isReady && data.isPlayingWave && data.current != nil }
    private var canNext: Bool { isActive && !data.upNext.isEmpty }

    /// Предыдущие треки плеера (если плеер стоит на текущем треке волны), текущий и следующие волны.
    private var strip: (items: [Item], current: Int) {
        guard let current = data.current else { return ([], 0) }
        var tracks: [(String, String)] = []
        if isActive, let player, player.queue.indices.contains(player.currentIndex),
           player.queue[player.currentIndex].id == current.id {
            let from = max(0, player.currentIndex - 2)
            tracks += player.queue[from..<player.currentIndex].map { ($0.id, $0.coverArtId ?? $0.albumId ?? $0.id) }
        }
        let index = tracks.count
        tracks.append((current.id, current.coverId))
        if isActive { tracks += data.upNext.prefix(2).map { ($0.id, $0.coverId) } }
        var seen: [String: Int] = [:]
        let items = tracks.map { id, cover in
            let n = seen[id, default: 0]
            seen[id] = n + 1
            return Item(key: n == 0 ? id : "\(id)#\(n)", trackId: id, coverId: cover)
        }
        return (items, index)
    }

    /// Обложка в центре: перелистнутая, пока волна её не догнала, иначе текущая.
    private func centerIndex(_ strip: (items: [Item], current: Int)) -> Int {
        pinned.flatMap { id in strip.items.firstIndex { $0.trackId == id } } ?? strip.current
    }

    /// Сосед виден только пока его тянут или он доезжает; предыдущий — только если «Назад» уведёт на него.
    private func showsNeighbor(_ slot: Int, item: Item) -> Bool {
        slot > 0 || back == .track || pinned != nil || item.trackId == leaving
    }

    // MARK: Жест

    #if os(macOS)
    fileprivate func gesture(strip: (items: [Item], current: Int), center: Int) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in dragChanged(value.translation, strip: strip, center: center) }
            .onEnded { value in dragEnded(value.translation, velocity: value.velocity, center: center) }
    }
    #endif

    fileprivate func dragChanged(_ translation: CGSize, strip: (items: [Item], current: Int), center: Int) {
        if horizontal == nil {
            horizontal = WaveSwipe.direction(translation)
            back = WaveSwipe.back(isActive: isActive, hasPreviousTrack: center > 0, position: player?.position ?? 0)
        }
        guard horizontal == true, !reduceMotion else { return }
        drag = WaveSwipe.offset(translation: translation.width, hasNext: center + 1 < strip.items.count,
                                hasPrevious: back == .track && center > 0, width: size)
    }

    fileprivate func dragEnded(_ translation: CGSize, velocity: CGSize, center: Int) {
        defer { horizontal = nil }
        guard horizontal == true else { return }
        // Позиция сейчас, а не в начале жеста: за время жеста трек мог перевалить за три секунды.
        back = WaveSwipe.back(isActive: isActive, hasPreviousTrack: center > 0, position: player?.position ?? 0)
        let outcome = WaveSwipe.outcome(translation: translation.width, velocity: velocity.width,
                                        width: size, canNext: canNext, canPrevious: back != .none)
        commit(outcome)
    }

    fileprivate func dragCancelled() {
        guard horizontal != nil else { return }
        horizontal = nil
        withAnimation(reduceMotion ? WaveMotion.reduced : WaveMotion.enter) { drag = 0 }
    }

    private func commit(_ outcome: WaveSwipe.Outcome) {
        let strip = self.strip
        let center = centerIndex(strip)
        let animation = reduceMotion ? WaveMotion.reduced : WaveMotion.enter
        switch outcome {
        case .cancel:
            withAnimation(animation) { drag = 0 }
        case .next:
            guard canNext, let next = strip.items[safe: center + 1] else { return withAnimation(animation) { drag = 0 } }
            haptic += 1
            leaving = strip.items[safe: center]?.trackId
            withAnimation(animation) { pinned = next.trackId; drag = 0 } completion: { leaving = nil }
            actions.skip()
        case .previous:
            guard isActive else { return withAnimation(animation) { drag = 0 } }
            // Как кнопка «Назад»: после трёх секунд тот же трек сначала, обложка остаётся.
            let target = WaveSwipe.back(isActive: true, hasPreviousTrack: center > 0, position: player?.position ?? 0)
            haptic += 1
            withAnimation(animation) {
                if target == .track, let previous = strip.items[safe: center - 1] { pinned = previous.trackId }
                drag = 0
            }
            actions.previous()
        }
    }
}

/// Жест обложки. На iPhone только горизонтальный UIKit-пан: вертикальный свайп остаётся закрытию плеера.
private struct CoverPan: ViewModifier {
    let cover: WaveSwipeCover
    let strip: (items: [WaveSwipeCover.Item], current: Int)
    let center: Int

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(HorizontalPan(
            onChanged: { t, _ in cover.dragChanged(t, strip: strip, center: center) },
            onEnded: { t, v in cover.dragEnded(t, velocity: v, center: center) },
            onCancelled: { cover.dragCancelled() }
        ))
        #else
        content.gesture(cover.gesture(strip: strip, center: center))
        #endif
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
