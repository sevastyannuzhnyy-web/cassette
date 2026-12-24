import SwiftUI

/// Широкий экран «Что включить?»: слева подборка, справа карта волны. Курс картой, полем или ползунком
/// включает волну, если она ещё не играла.
struct WavePicksDuo: View {
    let feed: WavePicksFeed
    let mapWidth: CGFloat
    /// Полка вайбов над списком; иначе листается вместе с ним.
    let pinsShelf: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 32
    @FocusState private var askFocused: Bool
    @State private var isDragging = false
    @State private var isTuning = false

    private static let topID = "picks-top"

    private var model: WaveModel { feed.model }
    private var isOffline: Bool { feed.steerFallback != nil }
    private var isLargeType: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let wiring = WaveWiring(container: feed.container, model: model, toasts: feed.toasts, startsOnSteer: true)
        let data = wiring.data, actions = wiring.actions
        HStack(alignment: .top, spacing: WavePicksLayout.columnGap) {
            picks(data, actions)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !model.isAbsent {
                WaveMapView(data: data, actions: actions, metrics: .side, accent: WaveRoomPalette.neutral.accent,
                            highlightTrackId: nil, isDragging: $isDragging)
                    .disabled(isOffline)
                    .allowsHitTesting(!isOffline)
                    .opacity(isOffline ? 0.5 : 1)
                    .modifier(WaveDarkPlate(cornerRadius: 28, padding: CassetteSpacing.s))
                    .frame(width: mapWidth)
                    .padding(.top, CassetteSpacing.m)
                    .padding(.bottom, mapBottom)
            }
        }
        .padding(.horizontal, WavePicksLayout.margin)
        #if os(iOS)
        // Заголовок свой, в колонке подборки; этот — для «Назад» на вложенных страницах.
        .navigationTitle(Text(verbatim: "Что включить?"))
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// Капсула плеера внизу карту не закрывает.
    private var mapBottom: CGFloat {
        #if os(macOS)
        return CassetteMacOSLayout.playerBarReservedHeight
        #else
        // iOS 26: мини-плеер уже в safe area.
        if #available(iOS 26.0, *) { return CassetteSpacing.l }
        return feed.container.playerState.hasNowPlaying ? CassetteSpacing.miniPlayerBottomMargin : CassetteSpacing.l
        #endif
    }

    // MARK: - Подборка

    /// Заголовок и поле стоят на месте, листается список; на крупном шрифте листается всё, иначе списку нет места.
    private func picks(_ data: WaveScreenData, _ actions: WaveActions) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isLargeType { header(data, actions) }
            if pinsShelf { shelf }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id(Self.topID)
                        if isLargeType { header(data, actions) }
                        if !pinsShelf { shelf }
                        WavePicksContent(feed: feed, style: .wide)
                    }
                    .padding(.top, CassetteSpacing.s)
                }
                .refreshable { await feed.pullToRefresh() }
                .onChange(of: model.picksRevision) { proxy.scrollTo(Self.topID, anchor: .top) }
                #if os(macOS)
                // Свой отступ под капсулу: окно убирает его на экране волны, и список под ним съезжал бы.
                .contentMargins(.bottom, CassetteMacOSLayout.playerBarReservedHeight, for: .scrollContent)
                #else
                .miniPlayerBottomMargin()
                #endif
            }
        }
    }

    @ViewBuilder
    private func header(_ data: WaveScreenData, _ actions: WaveActions) -> some View {
        HStack(spacing: CassetteSpacing.s) {
            Text(verbatim: "Что включить?")
                .font(.system(size: titleSize, weight: .bold))
                .cassetteTitleLines(2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            WavePicksReloadButton(feed: feed)
                .labelStyle(.iconOnly)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(minWidth: CassetteHitTarget.minimum, minHeight: CassetteHitTarget.minimum)
                .buttonStyle(.plain)
                .help(Text(verbatim: "Другие треки"))
        }
        .frame(minHeight: 56)
        if model.isAbsent {
            WavePicksNotice(feed: feed)
        } else {
            steer(data, actions)
            WavePicksSayLine(say: isOffline ? nil : WavePicksSay.make(data, isDragging: isDragging),
                             feed: feed, actions: actions)
        }
    }

    @ViewBuilder
    private var shelf: some View {
        if feed.showsVibes, !model.isAbsent {
            WaveVibeShelf(model: model, tile: 124, spacing: 14, margin: 0)
                .fixedSize(horizontal: false, vertical: true)
                // Отступ списка под капсулу достаётся и горизонтальной полке: ей он не нужен.
                .contentMargins(.bottom, 0, for: .scrollContent)
                .padding(.bottom, CassetteSpacing.s)
        }
    }

    // MARK: - Курс

    private func steer(_ data: WaveScreenData, _ actions: WaveActions) -> some View {
        let layout = isLargeType ? AnyLayout(VStackLayout(alignment: .leading, spacing: CassetteSpacing.s))
                                 : AnyLayout(HStackLayout(alignment: .top, spacing: CassetteSpacing.s))
        return layout {
            WaveAskField(text: actions.askDraft, focused: $askFocused, isAsking: data.isAsking,
                         // Почему нельзя, говорит строка под полем; в поле остаётся его имя.
                         blocked: isOffline ? "Скажи словами" : WaveCourseText.blocked(data), height: 44) { text in
                actions.send(text, clearing: actions.askDraft) { askFocused = false }
            }
            .modifier(WaveDarkPlate(cornerRadius: 22, padding: 0))
            .accessibilityHint(Text(verbatim: feed.fallbackText(WaveDevicePicksText.steer) ?? ""))
            // Сервер без ручек: ползунков нет, открывать нечего.
            if data.state == nil || data.tune != nil { tuneButton(data, actions) }
        }
    }

    private func tuneButton(_ data: WaveScreenData, _ actions: WaveActions) -> some View {
        let isEnabled = !isOffline && data.tune != nil
        return Button { isTuning = true } label: {
            WavePicksTuneLabel(fullWidth: isLargeType)
                #if os(macOS)
                .font(.system(size: 14))
                #endif
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityHint(Text(verbatim: feed.fallbackText(WaveDevicePicksText.steer) ?? "Ручки волны"))
        .popover(isPresented: $isTuning, arrowEdge: .opensBelow) {
            if let tune = data.tune {
                WaveTuneControls(data: data, tune: tune, accent: WaveRoomPalette.neutral.accent,
                                 isSteering: $isDragging, actions: actions)
                    .padding(CassetteSpacing.l)
                    .frame(width: 268)
                    .environment(\.colorScheme, .dark)
                    .presentationBackground(Color(white: 0.17))
                    .presentationCompactAdaptation(.popover)
            }
        }
    }
}

extension Edge {
    /// Поповер под кнопкой: Mac называет край кнопки, iPad край самого поповера.
    #if os(macOS)
    static let opensBelow = Edge.bottom
    #else
    static let opensBelow = Edge.top
    #endif
}

extension WaveMapMetrics {
    #if os(macOS)
    private static let sideDot = mac.dot
    #else
    private static let sideDot = phone.dot
    #endif
    /// Колонка 300…400 рядом с подборкой: обложки как на Mac, кнопки вне поля, как на iPhone.
    static let side = WaveMapMetrics(
        tile: 40, tileSpacing: 6, nowTile: 60, zoneRadius: 92, dot: sideDot,
        insets: WaveMapInsets(top: 40, leading: 36, bottom: 40, trailing: 36),
        chipHeight: 28, chipInset: 6, corner: 22, tileCorner: CassetteCornerRadius.s,
        maxTiles: 110, chipWidthVertical: 114, chipWidthHorizontal: 124, showsTooltip: true,
        chipsOutside: true
    )
}

/// Карта и поле волны рисуются белым по тёмному: в светлой теме под ними тёмная подложка.
private struct WaveDarkPlate: ViewModifier {
    let cornerRadius: CGFloat
    let padding: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isLight = colorScheme == .light
        content
            .environment(\.colorScheme, .dark)
            .padding(isLight ? padding : 0)
            .background(isLight ? Color(white: 0.11) : .clear,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
