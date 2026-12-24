import SwiftUI

/// Размеры карты: Mac и iPhone.
struct WaveMapMetrics {
    let tile: CGFloat
    let tileSpacing: CGFloat
    let nowTile: CGFloat
    let zoneRadius: CGFloat
    /// Точка курса без белого кольца.
    let dot: CGFloat
    let insets: WaveMapInsets
    let chipHeight: CGFloat
    let chipInset: CGFloat
    let corner: CGFloat
    let tileCorner: CGFloat
    let maxTiles: Int
    /// Примерные ширины кнопок по краям: под ними обложки не кладутся.
    let chipWidthVertical: CGFloat
    let chipWidthHorizontal: CGFloat
    let showsTooltip: Bool
    /// iPhone: кнопки направлений вне поля карты (сверху и снизу), обложки ими не закрыты.
    var chipsOutside = false

    /// Дальше этого от точки курса обложки не сдвигаются.
    let partReach: CGFloat = 78

    static let mac = WaveMapMetrics(
        tile: 40, tileSpacing: 6, nowTile: 60, zoneRadius: 112, dot: 36,
        insets: WaveMapInsets(top: 70, leading: 40, bottom: 70, trailing: 40),
        chipHeight: 36, chipInset: CassetteSpacing.m, corner: 24, tileCorner: CassetteCornerRadius.s,
        maxTiles: 110, chipWidthVertical: 142, chipWidthHorizontal: 146, showsTooltip: true
    )
    static let phone = WaveMapMetrics(
        tile: 24, tileSpacing: 3, nowTile: 40, zoneRadius: 52, dot: 28,
        insets: WaveMapInsets(top: 18, leading: 18, bottom: 18, trailing: 18),
        chipHeight: 28, chipInset: CassetteSpacing.s, corner: 22, tileCorner: CassetteCornerRadius.xs,
        maxTiles: 90, chipWidthVertical: 114, chipWidthHorizontal: 124, showsTooltip: false,
        chipsOutside: true
    )
}

/// Карта-пульт: обложки альбомов по осям «своё ↔ незнакомое» и «спокойнее ↔ энергичнее»,
/// точка курса, текущий трек, след сессии, пунктир «дальше». Точку тянут, по карте кликают,
/// кнопки по краям двигают курс на шаг (на iPhone они над и под полем).
struct WaveMapView: View {
    let data: WaveScreenData
    let actions: WaveActions
    let metrics: WaveMapMetrics
    let accent: Color
    /// Трек, названный в тексте под картой, на который навели: его обложка подсвечивается.
    var highlightTrackId: String?
    /// Точку курса тянут по карте или ползунком: она едет за пальцем без анимации.
    @Binding var isDragging: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.waveRenderHints) private var hints

    /// От пальца до точки курса; nil — карту не держат.
    @State private var dragOffset: CGSize?
    @State private var dragMoved = false
    @State private var lastDraft: WavePoint?
    @State private var hover: WaveTile?
    @State private var routeProgress: CGFloat = 1

    var body: some View {
        if metrics.chipsOutside {
            WaveGlassGroup {
                VStack(spacing: metrics.chipInset) {
                    upChip
                    field
                    bottomChips
                }
            }
        } else {
            field
        }
    }

    private var field: some View {
        GeometryReader { geo in
            content(size: geo.size)
        }
        .background(Color.black.opacity(0.26), in: RoundedRectangle(cornerRadius: metrics.corner))
        .overlay(RoundedRectangle(cornerRadius: metrics.corner).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        .onChange(of: data.upNext.prefix(3).map(\.id)) { _, _ in
            guard !reduceMotion else { return }
            routeProgress = 0
            withAnimation(.spring(duration: 0.62, bounce: 0).delay(0.22)) { routeProgress = 1 }
        }
    }

    // MARK: Раскладка

    private struct MapScene {
        let geometry: WaveMapGeometry
        let tiles: [WaveTile]
        let tileById: [String: WaveTile]
        let course: CGPoint?
        let committedCourse: CGPoint?
        let now: WaveTile?
        let route: [CGPoint]
        let trail: [CGPoint]
        let aheadAlbums: Set<String>
        let reactions: [String: WaveStep.Reaction]
        let playedAlbums: Set<String>
        let highlightAlbum: String?
    }

    private func scene(size: CGSize) -> MapScene {
        let geometry = WaveMapGeometry(size: size, insets: metrics.insets, bounds: data.map?.bounds)
        let current = data.current
        let ahead = Array(data.upNext.prefix(3))
        let answerAlbums = (data.state?.answerTrackIds ?? []).compactMap { data.track($0)?.albumId }
        let albums = data.map?.albums ?? []
        let history = data.state?.history ?? []
        // Шаг истории знает только точку: его альбом — ближайший на карте. Альбомы следа
        // держатся на карте, чтобы значки лайков и пропусков стояли на своих обложках.
        let recent = max(0, history.count - WaveMapLayout.trailLength - 1)
        let stepAlbums = history.map { step in
            WaveMapLayout.nearestAlbums(to: WavePoint(x: step.x, y: step.y), in: albums).first?.albumId
        }
        var priority: [String] = []
        if let current { priority.append(current.albumId) }
        priority += ahead.map(\.albumId) + answerAlbums + stepAlbums[recent...].reversed().compactMap { $0 }
        let chips = chipRects(size: size)
        let course = data.shownCourse.map { geometry.point($0) }
        func parted(_ tile: WaveTile, half: CGFloat) -> WaveTile {
            guard let course else { return tile }
            return WaveMapLayout.part(tile, from: course, dot: metrics.dot, half: half, reach: metrics.partReach, avoid: chips, in: size)
        }
        // Приоритетные обложки (текущий, «дальше», ответ) кладутся и под кнопки: их выводит из-под кнопок clear.
        let placed = WaveMapLayout.visibleTiles(
            albums: albums, geometry: geometry,
            tileSize: metrics.tile, spacing: metrics.tileSpacing, maxCount: metrics.maxTiles,
            priority: priority, focus: data.course, avoid: chips
        ).map { tile in
            var tile = tile
            tile.center = WaveMapLayout.clear(tile.center, half: metrics.tile / 2, of: chips, in: size)
            return tile
        }
        let tiles = placed.map { parted($0, half: metrics.tile / 2) }
        let byId = Dictionary(tiles.map { ($0.albumId, $0) }, uniquingKeysWith: { a, _ in a })
        func place(_ t: WaveTrack) -> CGPoint { byId[t.albumId]?.center ?? geometry.point(x: t.x, y: t.y) }

        // Плитка текущего крупнее обычной и в обводке: её тоже держит в поле и вне кнопок.
        let nowHalf = metrics.nowTile / 2 + 2.5
        let now = current.map { track in
            let home = byId[track.albumId]?.home ?? geometry.point(x: track.x, y: track.y)
            var tile = parted(WaveTile(albumId: track.albumId, coverArt: track.coverId, album: track.album, artist: track.artist,
                                       center: WaveMapLayout.clear(home, half: nowHalf, of: chips, in: size)), half: nowHalf)
            tile.scale = 1
            return tile
        }
        var reactions: [String: WaveStep.Reaction] = [:]
        var played: Set<String> = []
        var trail: [CGPoint] = []
        for (i, step) in history.enumerated() {
            let p = geometry.point(x: step.x, y: step.y)
            let tile = stepAlbums[i].flatMap { byId[$0] }
            if let tile {
                played.insert(tile.albumId)
                if step.reaction != .played { reactions[tile.albumId] = step.reaction }
            }
            // Текущий трек тоже может быть в истории (лайк): его шаг — это и есть «сейчас».
            if i >= recent, step.id != current?.id {
                trail.append(tile?.center ?? p)
            }
        }
        if let now { trail.append(now.center) }
        if let current, data.isCurrentLiked { reactions[current.albumId] = .liked }

        let highlightAlbum = highlightTrackId.flatMap { data.track($0)?.albumId }
        return MapScene(
            geometry: geometry, tiles: tiles, tileById: byId,
            course: course,
            committedCourse: data.course.map { geometry.point($0) },
            now: now,
            route: now.map { [$0.center] + ahead.map(place) } ?? [],
            trail: Array(trail.suffix(WaveMapLayout.trailLength + 1)),
            aheadAlbums: Set(ahead.map(\.albumId)),
            reactions: reactions, playedAlbums: played,
            highlightAlbum: highlightAlbum
        )
    }

    private func chipRects(size: CGSize) -> [CGRect] {
        guard !metrics.chipsOutside else { return [] }
        let h = metrics.chipHeight, inset = metrics.chipInset
        let v = metrics.chipWidthVertical, w = metrics.chipWidthHorizontal
        return [
            CGRect(x: (size.width - v) / 2, y: inset, width: v, height: h),
            CGRect(x: (size.width - v) / 2, y: size.height - inset - h, width: v, height: h),
            CGRect(x: inset, y: (size.height - h) / 2, width: w, height: h),
            CGRect(x: size.width - inset - w, y: (size.height - h) / 2, width: w, height: h),
        ]
    }

    // MARK: Слои

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        let s = scene(size: size)
        let offline = data.failure != nil || data.isLoading
        ZStack(alignment: .topLeading) {
            // Поле обрезает подложку, а обложки нет: у края видны их обводка и значки.
            ZStack(alignment: .topLeading) {
                axes(s)
                if let c = s.course {
                    Circle()
                        .fill(Color.white.opacity(0.05))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.11), lineWidth: 1))
                        .frame(width: metrics.zoneRadius * 2, height: metrics.zoneRadius * 2)
                        .position(c)
                        .opacity(offline ? 0.3 : 1)
                }
                lines(s).opacity(offline ? 0.3 : 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: metrics.corner))
            tiles(s, offline: offline)
            dragGhost(s)
            nowMark(s, offline: offline)
            if let c = s.course { courseDot.position(c).opacity(offline ? 0.35 : 1) }
            if let tile = hover.flatMap({ s.tileById[$0.albumId] }), metrics.showsTooltip, !isDragging { tooltip(tile, size: size) }
            if data.map == nil { emptyHint }
            if !metrics.chipsOutside { chips }
        }
        .frame(width: size.width, height: size.height)
        .animation(isDragging || reduceMotion ? nil : WaveMotion.move, value: data.shownCourse)
        .animation(WaveMotion.pick(WaveMotion.nowMove, reduceMotion: reduceMotion), value: data.current?.id)
        .contentShape(Rectangle())
        .gesture(dragGesture(s), including: data.canSteer ? .all : .subviews)
        #if os(macOS)
        .onContinuousHover { phase in
            switch phase {
            case .active(let p): hover = WaveMapLayout.tile(at: p, in: s.tiles, tileSize: metrics.tile)
            case .ended: hover = nil
            }
        }
        #endif
    }

    private func axes(_ s: MapScene) -> some View {
        let mid = s.geometry.point(x: (s.geometry.minX + s.geometry.maxX) / 2, y: (s.geometry.minY + s.geometry.maxY) / 2)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white.opacity(0.055)).frame(height: 1).offset(y: mid.y)
            Rectangle().fill(Color.white.opacity(0.055)).frame(width: 1).offset(x: mid.x)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func lines(_ s: MapScene) -> some View {
        ZStack {
            ForEach(Array(WaveMapLayout.trailSegments(s.trail).enumerated()), id: \.offset) { _, seg in
                WaveRoutePath(points: [seg.from, seg.to])
                    .stroke(WaveColors.label.opacity(seg.opacity), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            WaveRoutePath(points: s.route)
                .trim(from: 0, to: hints.isStatic ? 1 : routeProgress)
                .stroke(WaveColors.label.opacity(0.92),
                        style: StrokeStyle(lineWidth: metrics.tile > 30 ? 3 : 2.2, lineCap: .round, dash: [0.1, metrics.tile > 30 ? 7 : 5]))
        }
        .allowsHitTesting(false)
    }

    private func tiles(_ s: MapScene, offline: Bool) -> some View {
        let radius = metrics.zoneRadius + metrics.tile * 0.2
        let currentAlbum = data.current?.albumId
        return ForEach(s.tiles) { tile in
            let distance = s.course.map { hypot(tile.home.x - $0.x, tile.home.y - $0.y) } ?? .infinity
            let lit = distance <= radius
            let ahead = s.aheadAlbums.contains(tile.albumId)
            let highlighted = s.highlightAlbum == tile.albumId || hover?.albumId == tile.albumId
            let reaction = s.reactions[tile.albumId]
            let look = TileLook(lit: lit, ahead: ahead, highlighted: highlighted,
                                played: s.playedAlbums.contains(tile.albumId), disliked: reaction == .disliked, offline: offline)
            WaveCover(id: tile.coverArt, size: metrics.tile, cornerRadius: metrics.tileCorner)
                .saturation(look.saturation)
                .brightness(look.brightness)
                .overlay {
                    if ahead || highlighted {
                        RoundedRectangle(cornerRadius: metrics.tileCorner)
                            .strokeBorder(WaveColors.label.opacity(highlighted ? 1 : 0.9), lineWidth: 2)
                            .padding(-2)
                    }
                }
                .shadow(color: .black.opacity(ahead || highlighted ? 0.6 : 0), radius: 7, y: 4)
                .overlay(alignment: .topTrailing) {
                    if let reaction, reaction != .played { badge(reaction).offset(x: 6, y: -6) }
                }
                .opacity(tile.albumId == currentAlbum ? 0 : look.opacity)
                .scaleEffect(highlighted ? 1.08 : 1)
                .animation(.easeOut(duration: 0.28).delay(reduceMotion || isDragging ? 0 : WaveMapLayout.litDelay(distance: distance, radius: metrics.zoneRadius)), value: lit)
                .animation(.easeOut(duration: 0.16), value: highlighted)
                // Место и размер вне анимации зажигания: под пальцем обложки расступаются сразу.
                .scaleEffect(tile.scale)
                .position(tile.center)
                .zIndex(highlighted ? 3 : ahead ? 2 : lit ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private struct TileLook {
        let lit, ahead, highlighted, played, disliked, offline: Bool

        var opacity: Double {
            if offline { return played ? 0.2 : 0.14 }
            if highlighted || ahead || lit { return 1 }
            if disliked { return 0.2 }
            if played { return 0.62 }
            return 0.36
        }
        var saturation: Double {
            if offline || disliked { return 0 }
            if highlighted || ahead || lit { return 1 }
            return played ? 0.7 : 0.5
        }
        var brightness: Double { highlighted || ahead || lit || offline ? 0 : -0.08 }
    }

    private func badge(_ reaction: WaveStep.Reaction) -> some View {
        let size = metrics.tile > 30 ? WaveMetrics.badge : 14
        let symbol: String
        switch reaction {
        case .liked: symbol = "heart.fill"
        case .skipped: symbol = "forward.fill"
        case .disliked: symbol = "xmark"
        case .played: symbol = ""
        }
        return Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .bold))
            .foregroundStyle(reaction == .liked ? WaveColors.onLabel : WaveColors.label)
            .frame(width: size, height: size)
            .background(Circle().fill(reaction == .liked ? WaveColors.label : Color(white: 0.23)))
            .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
    }

    @ViewBuilder
    private func nowMark(_ s: MapScene, offline: Bool) -> some View {
        if let current = data.current, let now = s.now {
            ZStack {
                WaveCover(id: current.coverId, size: metrics.nowTile, cornerRadius: metrics.tileCorner + 3)
                    .id(current.coverId)
                    .transition(.opacity.animation(.easeInOut(duration: 0.3)))
            }
            .saturation(offline ? 0.15 : 1)
            .brightness(offline ? -0.3 : 0)
            .overlay(RoundedRectangle(cornerRadius: metrics.tileCorner + 3)
                .strokeBorder(WaveColors.label.opacity(offline ? 0.45 : 1), lineWidth: 2.5)
                .padding(-2.5))
            .shadow(color: .black.opacity(0.75), radius: 13, y: 12)
            .overlay(alignment: .topTrailing) {
                if data.isCurrentLiked {
                    badge(.liked)
                        .scaleEffect(metrics.tile > 30 ? 1.1 : 1)
                        .offset(x: 7, y: -7)
                        .transition(.scale(scale: 0.6).combined(with: .opacity).animation(WaveMotion.enter))
                }
            }
            .position(now.center)
            .zIndex(5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var courseDot: some View {
        Circle()
            .fill(accent)
            .frame(width: metrics.dot, height: metrics.dot)
            .background(Circle().fill(.white).padding(-3))
            .shadow(color: .black.opacity(0.5), radius: 5, y: 3)
            .zIndex(6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Во время тяги: пунктир от принятого курса к точке.
    @ViewBuilder
    private func dragGhost(_ s: MapScene) -> some View {
        if isDragging, let from = s.committedCourse, let c = s.course {
            WaveRoutePath(points: [from, c])
                .stroke(WaveColors.label.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 6]))
                .zIndex(4)
                .allowsHitTesting(false)
        }
    }

    private func tooltip(_ tile: WaveTile, size: CGSize) -> some View {
        HStack(spacing: CassetteSpacing.xs) {
            Text(verbatim: tile.album).fontWeight(.semibold)
            Text(verbatim: "— \(tile.artist)").foregroundStyle(WaveColors.secondary)
        }
        .font(.system(size: 12))
        .foregroundStyle(WaveColors.label)
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(white: 0.13).opacity(0.94), in: RoundedRectangle(cornerRadius: CassetteCornerRadius.standard))
        .overlay(RoundedRectangle(cornerRadius: CassetteCornerRadius.standard).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
        .fixedSize()
        .position(x: min(max(tile.center.x, 120), size.width - 120), y: max(16, tile.center.y - metrics.tile / 2 - 18))
        .allowsHitTesting(false)
        .zIndex(10)
    }

    private var emptyHint: some View {
        Text(verbatim: data.failure != nil ? "Карта появится, когда сервер ответит" : "Карта появится, когда волна включится")
            .font(.cassetteWaveMeta)
            .foregroundStyle(WaveColors.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
    }

    // MARK: Кнопки по краям

    private var chips: some View {
        WaveGlassGroup {
            ZStack {
                upChip
                    .frame(maxHeight: .infinity, alignment: .top)
                downChip
                    .frame(maxHeight: .infinity, alignment: .bottom)
                leftChip
                    .frame(maxWidth: .infinity, alignment: .leading)
                rightChip
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(metrics.chipInset)
        }
        .zIndex(20)
    }

    /// Под полем: «Только моё» слева, «Спокойнее» посередине, «Незнакомое» справа;
    /// на узком экране «Спокойнее» строкой выше.
    private var bottomChips: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: metrics.chipInset) {
                leftChip.frame(maxWidth: .infinity, alignment: .leading)
                downChip
                rightChip.frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(spacing: metrics.chipInset) {
                downChip
                HStack(spacing: metrics.chipInset) {
                    leftChip
                    Spacer(minLength: 0)
                    rightChip
                }
            }
        }
    }

    private var upChip: some View { chip(.up, title: "Энергичнее", symbol: "arrow.up") }
    private var downChip: some View { chip(.down, title: "Спокойнее", symbol: "arrow.down") }
    private var leftChip: some View { chip(.left, title: "Только моё", symbol: "arrow.left") }
    private var rightChip: some View { chip(.right, title: "Незнакомое", symbol: "arrow.right", trailingIcon: true) }

    private func chip(_ dir: WaveNudge, title: String, symbol: String, trailingIcon: Bool = false) -> some View {
        let enabled = data.canNudge(dir)
        return Button {
            actions.nudge(dir)
        } label: {
            HStack(spacing: metrics.chipHeight > 30 ? 7 : 4) {
                if !trailingIcon { Image(systemName: symbol) }
                Text(verbatim: title)
                if trailingIcon { Image(systemName: symbol) }
            }
            .font(.cassetteWaveChip)
            // Тяги стоят по краям карты фиксированной ширины: крупнее «large» три в ряд не влезают.
            .dynamicTypeSize(...DynamicTypeSize.large)
            .foregroundStyle(WaveColors.label)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, metrics.chipHeight > 30 ? 14 : 10)
            .frame(height: metrics.chipHeight)
            .contentShape(Capsule())
            .waveGlassCapsule()
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .modifier(NudgeShortcut(dir: dir))
        .help(Text(verbatim: helpText(dir, enabled: enabled)))
        .accessibilityLabel(Text(verbatim: title))
    }

    private func helpText(_ dir: WaveNudge, enabled: Bool) -> String {
        if data.failure != nil { return "Сервер не отвечает" }
        if !enabled, data.canSteer { return "Дальше некуда" }
        switch dir {
        case .up: return "Энергичнее (⌥↑)"
        case .down: return "Спокойнее (⌥↓)"
        case .left: return "Только моё"
        case .right: return "Незнакомое"
        }
    }

    /// ⌥↑ и ⌥↓ на Mac. ⌥← и ⌥→ уже заняты перемоткой на 10 секунд.
    private struct NudgeShortcut: ViewModifier {
        let dir: WaveNudge
        func body(content: Content) -> some View {
            switch dir {
            case .up: content.keyboardShortcut(.upArrow, modifiers: .option)
            case .down: content.keyboardShortcut(.downArrow, modifiers: .option)
            default: content
            }
        }
    }

    // MARK: Тяга и клик

    private func dragGesture(_ s: MapScene) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard let course = s.committedCourse ?? s.course else { return }
                if dragOffset == nil {
                    let fromRing = hypot(value.startLocation.x - course.x, value.startLocation.y - course.y) <= metrics.zoneRadius * 0.6
                    dragOffset = fromRing ? CGSize(width: course.x - value.startLocation.x, height: course.y - value.startLocation.y) : .zero
                    dragMoved = false
                }
                // Порог 4 pt отличает клик от тяги.
                if !dragMoved, hypot(value.translation.width, value.translation.height) < 4 { return }
                dragMoved = true
                if !isDragging { isDragging = true }
                let offset = dragOffset ?? .zero
                let p = CGPoint(x: value.location.x + offset.width, y: value.location.y + offset.height)
                let draft = pulled(s.geometry.course(at: p))
                lastDraft = draft
                actions.setDraft(draft)
            }
            .onEnded { value in
                defer {
                    dragOffset = nil
                    dragMoved = false
                    lastDraft = nil
                    isDragging = false
                }
                if dragMoved {
                    if let draft = lastDraft { actions.setCourse(draft) }
                } else {
                    actions.setCourse(pulled(s.geometry.course(at: tapTarget(value.location, s))))
                }
            }
    }

    private func tapTarget(_ p: CGPoint, _ s: MapScene) -> CGPoint {
        // Играющая обложка крупнее и лежит поверх остальных.
        if let now = s.now, WaveMapLayout.tile(at: p, in: [now], tileSize: metrics.nowTile) != nil {
            return WaveMapLayout.target(ofTap: p, in: [now], tileSize: metrics.nowTile)
        }
        return WaveMapLayout.target(ofTap: p, in: s.tiles, tileSize: metrics.tile)
    }

    private func pulled(_ p: WavePoint) -> WavePoint {
        WaveMapLayout.pullToCloud(p, albums: data.map?.albums ?? [])
    }
}

/// «Дальше»: скруглённая ломаная через центры следующих обложек (углы срезаны через середины).
struct WaveRoutePath: Shape {
    var points: [CGPoint]

    /// Линия едет вместе с обложками, когда они расступаются.
    var animatableData: WavePathPoints {
        get { WavePathPoints(points: points) }
        set { points = newValue.points }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }
        path.move(to: points[0])
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[i])
        }
        path.addLine(to: points[points.count - 1])
        return path
    }
}

/// Точки линии для анимации. Число точек сменилось: линия встаёт на новые сразу, а не летит из угла.
nonisolated struct WavePathPoints: VectorArithmetic {
    var points: [CGPoint]

    static var zero: WavePathPoints { WavePathPoints(points: []) }

    static func + (a: WavePathPoints, b: WavePathPoints) -> WavePathPoints {
        guard a.points.count == b.points.count else { return a.points.isEmpty ? b : a }
        return WavePathPoints(points: zip(a.points, b.points).map { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) })
    }

    static func - (a: WavePathPoints, b: WavePathPoints) -> WavePathPoints {
        guard a.points.count == b.points.count else { return .zero }
        return WavePathPoints(points: zip(a.points, b.points).map { CGPoint(x: $0.x - $1.x, y: $0.y - $1.y) })
    }

    mutating func scale(by rhs: Double) {
        points = points.map { CGPoint(x: $0.x * rhs, y: $0.y * rhs) }
    }

    var magnitudeSquared: Double {
        points.reduce(0) { $0 + Double($1.x * $1.x + $1.y * $1.y) }
    }
}
