import SwiftUI

/// Вкладка «Волна»: «Что включить?». Любимое вперемешку с другим, разных вайбов, под время суток;
/// тап по треку включает его, и волна идёт от него. Широкий экран (Mac, iPad): рядом карта волны,
/// на узком «Скажи словами» и «Точнее» открывают лист курса.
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var isPullRefreshing = false
    @State private var isAskingPassword = false
    @State private var songToAddToPlaylist: DisplayableSong?
    /// nil до первого замера.
    @State private var size: CGSize?

    var body: some View {
        let feed = WavePicksFeed(container: container, model: model, toasts: toasts,
                                 isPullRefreshing: $isPullRefreshing, isAskingPassword: $isAskingPassword,
                                 songToAddToPlaylist: $songToAddToPlaylist)
        let layout = layout
        Group {
            switch layout {
            case .duo(let map):
                WavePicksDuo(feed: feed, mapWidth: map,
                             pinsShelf: WavePicksLayout.pinsShelf(height: size?.height ?? 0,
                                                                  isLargeType: dynamicTypeSize.isAccessibilitySize))
            case .phone:
                #if os(iOS)
                WavePicksPhone(feed: feed)
                #endif
            case nil:
                Color.clear
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        // Рядом с картой поле ввода вверху: клавиатура ничего не закрывает, и раскладка под ней не сжимается.
        .ignoresSafeArea(.keyboard, edges: layout == .phone ? [] : .bottom)
        .modifier(WavePicksLifecycle(feed: feed))
    }

    private var layout: WavePicksLayout? {
        #if os(iOS)
        if horizontalSizeClass == .compact { return .phone }
        return size.map { .fitting(width: $0.width) }
        #else
        // Окно не уже 1100: обе колонки помещаются всегда, листа курса на маке нет.
        return size.map {
            let fitting = WavePicksLayout.fitting(width: $0.width)
            return fitting == .phone ? .duo(map: WavePicksLayout.mapMin) : fitting
        }
        #endif
    }
}

#if os(iOS)
/// Узкий экран: одна колонка, курс в листе.
private struct WavePicksPhone: View {
    let feed: WavePicksFeed

    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case ask, course
        var id: Self { self }
    }

    /// Первая строка списка: новый список открывается с неё.
    private static let topRowID = "picks-top"

    private var model: WaveModel { feed.model }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if !model.isAbsent {
                    steerRow.id(Self.topRowID)
                    vibeRow
                } else if model.picksFallback != .library {
                    WavePicksNotice(feed: feed)
                        .listRowSeparator(.hidden)
                        .id(Self.topRowID)
                }
                WavePicksContent(feed: feed, style: .phone)
            }
            .onChange(of: model.picksRevision) {
                let hasTopRow = !model.isAbsent || model.picksFallback != .library
                proxy.scrollTo(hasTopRow ? Self.topRowID : model.picks.first?.id, anchor: .top)
            }
        }
        .listStyle(.plain)
        .navigationTitle(Text(verbatim: "Что включить?"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { WavePicksReloadButton(feed: feed) }
        }
        .refreshable { await feed.pullToRefresh() }
        .sheet(item: $sheet) { sheet in
            WaveCourseSheetHost(focusesAsk: sheet == .ask, startsOnSteer: true)
        }
    }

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
            WavePicksNotice(feed: feed)
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: CassetteSpacing.xs, leading: 16, bottom: CassetteSpacing.s, trailing: 16))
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
                .background(CassetteColors.backgroundSecondary, in: WavePicksTuneLabel.shape)
                .contentShape(WavePicksTuneLabel.shape)
        }
        .accessibilityHint(Text(verbatim: feed.fallbackText(WaveDevicePicksText.steer) ?? "Описать, что хочется послушать"))
    }

    private func courseButton(fullWidth: Bool) -> some View {
        Button { sheet = .course } label: { WavePicksTuneLabel(fullWidth: fullWidth) }
            .accessibilityHint(Text(verbatim: feed.fallbackText(WaveDevicePicksText.steer) ?? "Курс волны на карте и ручки"))
    }

    @ViewBuilder
    private var vibeRow: some View {
        if feed.showsVibes {
            WaveVibeShelf(model: model)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: CassetteSpacing.m, leading: 0, bottom: CassetteSpacing.l, trailing: 0))
        }
    }
}
#endif
