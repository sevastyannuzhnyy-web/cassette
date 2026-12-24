import SwiftUI

// iPhone: лист «Курс волны» с картой и его подключение к WaveModel.
// Плашка, меню и панель курса в WaveBlockVariants.swift.

/// Лист «Курс волны»: карта, «почему» или ответ Claude, поле словами, «Дальше».
struct WaveCourseSheet: View {
    let data: WaveScreenData
    let actions: WaveActions
    let palette: WaveRoomPalette
    var focusesAsk = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var askFocused: Bool
    @State private var hoverRef: String?
    @State private var isDragging = false
    /// Тянут ползунок курса. Текст под картой не меняется на «Рядом»: другая высота сдвинула бы ползунок под пальцем.
    @State private var isSliding = false

    var body: some View {
        let suggesting = askFocused && askText.wrappedValue.isEmpty && data.canSteer && !data.isAsking
        var say = WaveSay.make(data, isDragging: isDragging, suggesting: suggesting)
        say.showsReset = false
        return VStack(spacing: 0) {
            header
            // Всё под шапкой прокручивается: клавиатура выезжает системно и поднимает поле, ничего не прячется
            // и не сжимается; свайп вниз по листу убирает клавиатуру вслед за пальцем, как в Сообщениях.
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        WaveMapView(data: data, actions: actions, metrics: .phone, accent: palette.accent,
                                    highlightTrackId: hoverRef,
                                    isDragging: Binding(get: { isDragging || isSliding }, set: { isDragging = $0 }))
                            .aspectRatio(1, contentMode: .fit)
                            // Под клавиатурой тап по карте только убирает её, а не поворачивает волну;
                            // свайп по ней прокручивает лист и тоже убирает клавиатуру.
                            .overlay {
                                if askFocused {
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture { askFocused = false }
                                }
                            }
                            .id(Self.mapId)
                        // Тихой строке «Начну с …» запас под подсказки не нужен: поле сразу под ней.
                        WaveHugHeight(minHeight: say.quiet ? 0 : 84) {
                            WaveSayView(say: say, actions: actions, lineHeight: 20,
                                        maxLines: dynamicTypeSize.isAccessibilitySize ? 5 : nil,
                                        scrollsSuggestions: true, actionsBelow: true,
                                        onSuggestion: { s in askText.wrappedValue = s; askFocused = true })
                        }
                        .padding(.top, 14)
                        .contentShape(Rectangle())
                        .onTapGesture { askFocused = false }
                        HStack(spacing: CassetteSpacing.m) {
                            WaveAskField(text: askText, focused: $askFocused, isAsking: data.isAsking,
                                         blocked: WaveCourseText.blocked(data), height: 46, onSubmit: { actions.send($0, clearing: askText) { askFocused = false } })
                            // Как у поля поиска: «Отменить» закрывает поле, черновик остаётся.
                            if askFocused {
                                Button { askFocused = false } label: {
                                    Text(verbatim: "Отменить")
                                        .font(.system(size: 17))
                                        .foregroundStyle(WaveColors.label)
                                        .fixedSize()
                                        .frame(minHeight: 46)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                        }
                        .animation(reduceMotion ? WaveMotion.reduced : .smooth(duration: 0.3), value: askFocused)
                        .padding(.top, 6)
                        .id(Self.askFieldId)
                        // Вставленная фраза растит поле на несколько строк: лист едет за нижним краем,
                        // иначе текст и «Отправить» остаются под клавиатурой.
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.contentSpace)).maxY } action: { _ in
                            guard askFocused else { return }
                            withAnimation(reduceMotion ? WaveMotion.reduced : .smooth(duration: 0.25)) {
                                proxy.scrollTo(Self.askFieldId, anchor: .bottom)
                            }
                        }
                        Group {
                            if let tune = data.tune {
                                WaveTuneControls(data: data, tune: tune, accent: palette.accent, isSteering: $isSliding, actions: actions)
                                    .padding(.top, 18)
                            }
                            if !data.upNext.isEmpty {
                                next.padding(.top, 18)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { askFocused = false }
                    }
                    .padding(.bottom, CassetteSpacing.l)
                    .coordinateSpace(.named(Self.contentSpace))
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                // Поле над клавиатурой: прокрутка в такт её выезду, без своей кривой поверх системной.
                // Поле закрылось — лист снова сверху, с картой целиком.
                .onChange(of: askFocused) { _, focused in
                    withAnimation(reduceMotion ? WaveMotion.reduced : .smooth(duration: 0.35)) {
                        if focused {
                            proxy.scrollTo(Self.askFieldId, anchor: .bottom)
                        } else {
                            proxy.scrollTo(Self.mapId, anchor: .top)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .background {
            LinearGradient(colors: [palette.surface, palette.bottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { if focusesAsk { askFocused = true } }
    }

    private static let askFieldId = "wave-ask-field"
    private static let mapId = "wave-map"
    private static let contentSpace = "wave-course-content"

    /// Черновик живёт в модели волны: закрыл лист посреди набора, открыл снова — текст на месте.
    private var askText: Binding<String> { actions.askDraft }

    /// «Как обычно» слева — действие, поэтому стеклянная кнопка, как крестик справа; курс уже обычный —
    /// кнопка гаснет, но остаётся на месте. Без иконки: с ней кнопка шире половины и сдвигает заголовок.
    private var header: some View {
        // Нажали «Как обычно» — кнопка гаснет сразу, не дожидаясь ответа.
        let canReset = !isDefault && data.canSteer && data.pendingCourse != WaveModel.resetLabel
        return HStack(spacing: CassetteSpacing.s) {
            Button(action: actions.reset) {
                Text(verbatim: "Как обычно")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WaveColors.label)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, CassetteSpacing.m)
                    .frame(height: 36)
                    .waveGlassCapsule()
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canReset)
            .opacity(canReset ? 1 : 0.4)
            .accessibilityHint(Text(verbatim: "Вернуть курс «как обычно»"))
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "Курс волны")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WaveColors.label)
                .fixedSize()
                .onTapGesture { askFocused = false }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WaveColors.label)
                    .frame(width: 36, height: 36)
                    .waveGlassCircle()
                    .cassetteHitTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Закрыть"))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .animation(reduceMotion ? WaveMotion.reduced : .easeOut(duration: 0.2), value: canReset)
        .frame(height: 50)
        .padding(.top, 6)
    }

    private var isDefault: Bool { data.state?.isDefault ?? true }

    private var next: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Дальше")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WaveColors.secondary)
                .padding(.bottom, CassetteSpacing.xs)
            // На крупном шрифте под ползунками одна песня: три съели бы карту.
            ForEach(data.upNext.prefix(dynamicTypeSize.isAccessibilitySize && data.tune != nil ? 1 : 3), id: \.id) { track in
                HStack(spacing: CassetteSpacing.m) {
                    WaveCover(id: track.coverId, size: 42, cornerRadius: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: track.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(WaveColors.label)
                        Text(verbatim: track.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(WaveColors.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(height: 54)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Высота по содержимому (не меньше `minHeight`), а не сколько дадут: короткий текст не отнимает место
/// у карты, длинный упирается в свой предел строк и прокручивается внутри.
private struct WaveHugHeight: Layout {
    let minHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let ideal = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: max(minHeight, ideal))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

// MARK: - Подключение к WaveModel (MainTabView)

/// Плашка «Курс», подключённая к WaveModel.
struct WaveCourseAccessoryHost: View {
    let onOpen: () -> Void

    @Environment(\.appContainer) private var container
    @Environment(ToastService.self) private var toasts

    var body: some View {
        if let container {
            let wiring = WaveWiring(container: container, model: container.waveModel, toasts: toasts)
            #if os(iOS)
            if #available(iOS 26.0, *) {
                WaveAccessoryPlacementReader { inline in
                    WaveCourseMiniPlayer(data: wiring.data, actions: wiring.actions, isInline: inline, onOpen: onOpen)
                }
            } else {
                WaveCourseMiniPlayer(data: wiring.data, actions: wiring.actions, onOpen: onOpen)
            }
            #else
            WaveCourseMiniPlayer(data: wiring.data, actions: wiring.actions, onOpen: onOpen)
            #endif
        }
    }
}

/// Лист «Курс волны», подключённый к WaveModel. Комната листа из уже извлечённого цвета обложки.
struct WaveCourseSheetHost: View {
    /// «Скажи словами» с экрана подборки: лист открывается с клавиатурой в поле.
    var focusesAsk = false
    var startsOnSteer = false

    @Environment(\.appContainer) private var container
    @Environment(ToastService.self) private var toasts
    @Environment(DominantColorExtractor.self) private var colorExtractor

    var body: some View {
        if let container {
            let wiring = WaveWiring(container: container, model: container.waveModel, toasts: toasts,
                                    startsOnSteer: startsOnSteer)
            let data = wiring.data
            let palette = data.current.flatMap { colorExtractor.cachedColor(for: $0.coverId) }
                .map { WaveRoomPalette(color: $0) } ?? .neutral
            // Лист после «Скажи словами» остаётся открытым: тосты ответа (ошибка, «Включить сейчас») здесь, иначе они под листом.
            WaveCourseSheet(data: data, actions: wiring.actions, palette: palette, focusesAsk: focusesAsk)
                .preference(key: ToastAtTopKey.self, value: true)
                .toastOverlay()
        }
    }
}

#if os(iOS)
/// Читает, свёрнута ли плашка в строку таббара (как MiniPlayerPlacementReader).
@available(iOS 26.0, *)
private struct WaveAccessoryPlacementReader<Content: View>: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement: TabViewBottomAccessoryPlacement?
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(placement == .inline)
    }
}
#endif
