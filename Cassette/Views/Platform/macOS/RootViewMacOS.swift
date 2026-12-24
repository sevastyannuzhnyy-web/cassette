// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
import Combine
import SwiftUI
import SwiftData
import SwiftSonic

struct RootViewMacOS: View {
    @Environment(\.appContainer) private var container
    @Query(sort: \PinnedItem.sortOrder) private var pinnedItems: [PinnedItem]
    @State private var selection: SidebarDestination? = .section(.wave)
    /// Открытое закреплённое: страница остаётся, даже если его открепили, пока она открыта.
    @State private var openedPin: PinRef?
    @State private var searchQuery: String = ""
    @State private var isSearchFocused = false
    @State private var isShowingFullPlayer = false
    /// Поверх подборки раздела «Волна» открыт полный экран волны.
    @State private var isShowingWave = false
    @State private var navigationPath = NavigationPath()
    /// Откуда полный экран волны открыли полосой плеера: «Назад» возвращает туда, с поиском и страницами.
    @State private var placeBeforeWave: Place?
    @State private var rail = RailModel()
    /// Высота полосы тулбара: кнопка раскрытия рейки встаёт не выше неё, там клики забирает окно.
    @State private var toolbarHeight: CGFloat = 0

    var body: some View {
        railHandlers(navigationHandlers(commandHandlers(mainContent)))
    }

    private struct Place {
        let selection: SidebarDestination?
        let openedPin: PinRef?
        let searchQuery: String
        let navigationPath: NavigationPath
        let isShowingWave: Bool
    }

    /// Контент начинается справа от рейки через тот же зазор и едет вместе с ней.
    private var contentLeading: CGFloat {
        CassetteRailLayout.windowInset + rail.width + CassetteRailLayout.contentGap
    }

    /// Без волны на сервере нет и её экрана.
    private var isWaveOpen: Bool { isShowingWave && container?.waveModel.isAbsent != true }

    /// На полном экране волны своя сцена и свои кнопки: полосы плеера там нет.
    private var isOnWave: Bool {
        searchQuery.isEmpty && selection == .section(.wave) && isWaveOpen && navigationPath.isEmpty
    }

    private var railToggleTop: CGFloat {
        max(CassetteRailLayout.toggleTop, toolbarHeight - CassetteRailLayout.windowInset)
    }

    /// Высота окна, при которой рейка видна целиком, но не выше экрана. Ниже неё колонка рейки
    /// переполняла окно: бар плеера и сервер уходили за нижний край, контент — под светофор.
    private var windowMinHeight: CGFloat {
        let needed = RailState.minimumHeight(toggleTop: railToggleTop, isExpanded: rail.isExpanded)
            + 2 * CassetteRailLayout.windowInset
        return min(needed, NSScreen.main?.visibleFrame.height ?? needed)
    }

    private var contentMinHeight: CGFloat { max(500, windowMinHeight - toolbarHeight) }

    private var mainContent: some View {
        ZStack(alignment: .topLeading) {
            MainWindowConfigurator(isFullPlayerVisible: isShowingFullPlayer, minHeight: windowMinHeight)
                .frame(width: 0, height: 0)

            contentArea
                // Узкий раздел (список, пустой экран) не должен сжимать к середине всю стопку с рейкой.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, contentLeading)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { toolbarHeight = $0 }
                // Полный плеер закрывает всё окно: VoiceOver не должен ходить по тому, что под ним.
                .accessibilityHidden(isShowingFullPlayer)

            RailView(
                model: rail,
                selection: selection,
                pinnedItems: pinnedItems,
                toggleTop: railToggleTop,
                onSelect: select
            )
            .padding([.leading, .top, .bottom], CassetteRailLayout.windowInset)
            .ignoresSafeArea()
            .accessibilityHidden(isShowingFullPlayer)

            if isShowingFullPlayer {
                FullPlayerExpandedView(isPresented: $isShowingFullPlayer)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                    .zIndex(1)
                    .toolbar(.hidden, for: .windowToolbar)
            }
        }
        // Стопка лежит под полосой тулбара (её safe area), рейка — от верха окна.
        .frame(minWidth: 1100, minHeight: contentMinHeight)
        // Минимум окна SwiftUI берёт с корня сцены, а не отсюда: корень ставит его по этому значению.
        .preference(key: MainWindowMinHeightKey.self, value: contentMinHeight)
        // На экране волны внизу прогресс и поле ввода: тосты встают наверх, к полосе тулбара.
        .preference(key: ToastTopBandKey.self, value: isOnWave && !isShowingFullPlayer ? toolbarHeight : nil)
        .toolbar {
            railToolbarSpacer
            ToolbarItem(placement: .principal) { Spacer() }
                .cassetteSharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                ToolbarSearchField(text: typedQuery, isEditing: $isSearchFocused)
                    .frame(width: 220)
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .onChange(of: selection) { _, selection in
            if isShowingFullPlayer { withAnimation { isShowingFullPlayer = false } }
            if selection != .section(.wave) {
                isShowingWave = false
                placeBeforeWave = nil
            }
        }
    }

    private var contentArea: some View {
        detailContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Content margins rather than a safeAreaInset: an inset shrinks the scroll
            // view, leaving a strip that belongs to no scroll view and answers neither
            // click nor scroll wheel. Margins keep the scroll view full height and inset
            // its content instead. Verified to propagate from here into the Lists nested
            // inside the NavigationStack below.
            .contentMargins(.bottom, isOnWave ? 0 : CassetteMacOSLayout.playerBarReservedHeight, for: .scrollContent)
            .overlay(alignment: .bottom) {
                if !isOnWave {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: Color(nsColor: .windowBackgroundColor).opacity(0.6), location: 0.5),
                            .init(color: Color(nsColor: .windowBackgroundColor), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 80)
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if !isOnWave {
                    BottomPlayerBar(onArtworkTap: openNowPlaying)
                        .frame(maxWidth: 600)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 16)
                }
            }
            // Закреплённое, вытащенное из рейки на контент, открепляется.
            .onDrop(of: [.cassetteRailPin], delegate: RailUnpinDropDelegate { ref in
                PinActions.unpin(itemType: ref.itemType, itemId: ref.itemId, container: container)
            })
    }

    /// Без сайдбара кнопки «назад» встают сразу за светофором, то есть на раскрытую рейку.
    /// Пустой элемент отодвигает их к началу контента.
    @ToolbarContentBuilder
    private var railToolbarSpacer: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Color.clear
                .frame(width: max(contentLeading - CassetteRailLayout.trafficLightsWidth, 0), height: 1)
                .accessibilityHidden(true)
        }
        .cassetteSharedBackgroundVisibility(.hidden)
    }

    // MARK: - Поиск

    /// Набранное на вложенной странице открывает результаты поиска.
    private var typedQuery: Binding<String> {
        Binding { searchQuery } set: { query in
            guard query != searchQuery else { return }
            searchQuery = query
            if !query.isEmpty { navigationPath = NavigationPath() }
        }
    }

    // MARK: - Rail

    /// Выбор раздела или закреплённого начинает его с корня: без старого поиска и вложенных страниц.
    private func select(_ destination: SidebarDestination) {
        if case .pinned(let id) = destination {
            openedPin = pinnedItems.first { $0.id == id }.flatMap(Self.ref)
        }
        placeBeforeWave = nil
        searchQuery = ""
        navigationPath = NavigationPath()
        withAnimation { isShowingWave = false }
        selection = destination
    }

    /// Клик по полосе плеера: играет Волна — её полный экран, иначе полный плеер.
    private func openNowPlaying() {
        switch WaveCapsuleTarget(container) {
        case .wave:
            let place = Place(selection: selection, openedPin: openedPin, searchQuery: searchQuery,
                              navigationPath: navigationPath, isShowingWave: isShowingWave)
            select(.section(.wave))
            placeBeforeWave = place
            withAnimation { isShowingWave = true }
        case .player:
            withAnimation { isShowingFullPlayer = true }
        }
    }

    private func closeWave() {
        let place = placeBeforeWave
        placeBeforeWave = nil
        withAnimation { isShowingWave = place?.isShowingWave ?? false }
        guard let place else { return }
        openedPin = place.openedPin
        selection = place.selection
        searchQuery = place.searchQuery
        navigationPath = place.navigationPath
    }

    private static func ref(_ item: PinnedItem) -> PinRef? {
        guard let type = PinnedItemType(rawValue: item.itemType) else { return nil }
        return PinRef(
            itemType: type,
            itemId: item.itemId,
            displayName: item.displayName,
            displaySubtitle: item.displaySubtitle,
            coverArtId: item.coverArtId
        )
    }

    /// ⌃⌘S и ⌘1…⌘0 из меню View.
    private func railHandlers(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .cassetteToggleRail)) { _ in
                rail.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteSelectSection)) { note in
                guard let raw = note.userInfo?["section"] as? String,
                      let section = SidebarSection(rawValue: raw) else { return }
                select(.section(section))
            }
    }

    /// Split out of `body`: with every command handler inline, the chain grew past what the
    /// type checker will solve in reasonable time.
    private func commandHandlers(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .cassetteTogglePlayPause)) { _ in
                Task { await handleTogglePlayPause() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteSkipNext)) { _ in
                Task { try? await container?.playerService.skipToNext() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteSkipPrevious)) { _ in
                Task { try? await container?.playerService.skipToPrevious() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteSeekBackward)) { _ in
                Task { await seekRelative(-Self.seekStep) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteSeekForward)) { _ in
                Task { await seekRelative(Self.seekStep) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteToggleShuffle)) { _ in
                Task { await container?.playerService.toggleShuffle() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteToggleFavorite)) { _ in
                Task { await toggleCurrentTrackFavorite() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteToggleRepeat)) { _ in
                Task {
                    guard let container else { return }
                    await container.playerService.setRepeatMode(container.playerState.repeatMode.next)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteOpenFullPlayer)) { _ in
                withAnimation { isShowingFullPlayer = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteOpenFullPlayerLyrics)) { _ in
                withAnimation { isShowingFullPlayer = true }
            }
    }

    /// Second half of the handlers: Xcode 26.3's type checker gives up on the full chain in one expression.
    private func navigationHandlers(_ content: some View) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .cassetteFocusSearch)) { _ in
                guard isShowingFullPlayer else { return }
                // Под полным плеером тулбара нет: фокус просим ещё раз, когда он вернётся.
                withAnimation { isShowingFullPlayer = false } completion: {
                    NotificationCenter.default.post(name: .cassetteFocusSearch, object: nil)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteSelectAlbums)) { _ in
                selection = .section(.albums)
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToAlbum)) { note in
                guard let id   = note.userInfo?["albumId"]   as? String,
                      let name = note.userInfo?["albumName"]  as? String else { return }
                let coverArtId = note.userInfo?["coverArtId"] as? String
                withAnimation { isShowingFullPlayer = false }
                selection = .section(.home)
                navigationPath.append(HomeDestination.albumById(id: id, name: name, subtitle: "", coverArtId: coverArtId, hasZoomSource: false))
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToArtist)) { note in
                guard let id   = note.userInfo?["artistId"]   as? String,
                      let name = note.userInfo?["artistName"]  as? String else { return }
                let coverArtId = note.userInfo?["coverArtId"] as? String
                withAnimation { isShowingFullPlayer = false }
                selection = .section(.home)
                navigationPath.append(HomeDestination.artistById(id: id, name: name, coverArtId: coverArtId))
            }
            .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToPlaylist)) { note in
                guard let id   = note.userInfo?["playlistId"] as? String,
                      let name = note.userInfo?["name"]       as? String else { return }
                let coverArtId = note.userInfo?["coverArtId"] as? String
                withAnimation { isShowingFullPlayer = false }
                selection = .section(.home)
                navigationPath.append(HomeDestination.playlistById(id: id, name: name, coverArtId: coverArtId, hasZoomSource: false))
            }
    }

    // MARK: - Playback

    /// How far the Skip Back / Skip Forward menu commands move.
    private static let seekStep: TimeInterval = 10

    /// Relative seek built on the existing absolute `seek(to:)` — the one chokepoint every
    /// seek caller already goes through. It refuses live streams and non-finite targets on
    /// its own but does not clamp, so the bounds are applied here.
    private func seekRelative(_ delta: TimeInterval) async {
        guard let container else { return }
        let state = container.playerState
        guard state.currentTrack != nil, !state.isLiveStream else { return }
        let duration = state.duration
        guard duration > 0 else { return }
        let target = min(max(state.position + delta, 0), duration)
        await container.playerService.seek(to: target)
    }

    /// The Playback menu's ⌘L. Lives here because the root view is always mounted, where the
    /// player surfaces come and go; FavoritesService tells them afterwards (`.cassetteFavoriteDidChange`).
    private func toggleCurrentTrackFavorite() async {
        guard let container, let track = container.playerState.currentTrack else { return }
        let isFavorite = container.favoritesService.isFavorite(itemType: .song, itemId: track.id)
        do {
            if isFavorite {
                try await container.favoritesService.unstar(itemType: .song, itemId: track.id)
            } else {
                try await container.favoritesService.star(itemType: .song, itemId: track.id)
            }
        } catch {
            container.toastService.showError(String(localized: "Couldn't update favorites. Please try again."))
        }
    }

    private func handleTogglePlayPause() async {
        guard let container else { return }
        if container.playerState.playbackState == .playing {
            await container.playerService.pause()
        } else {
            await container.playerService.resume()
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailContent: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if !searchQuery.isEmpty {
                    SearchView(searchQuery: $searchQuery, path: $navigationPath)
                } else {
                    detailView(for: selection ?? .section(.wave))
                }
            }
            .navigationDestination(for: HomeDestination.self) { destination in
                switch destination {
                case .album(let album):
                    AlbumDetailMacOS(albumId: album.id, albumName: album.name, coverArtId: album.coverArt)
                case .artist(let artist):
                    ArtistDetailMacOS(artistId: artist.id, artistName: artist.name, coverArtId: artist.coverArt)
                case .playlist(let playlist):
                    PlaylistDetailMacOS(playlistId: playlist.id, name: playlist.name, coverArtId: playlist.coverArt)
                case .downloadedAlbum(let display):
                    AlbumDetailMacOS(albumId: display.albumId, albumName: display.name, coverArtId: display.coverArtId)
                case .albumById(let id, let name, _, let coverArtId, _):
                    AlbumDetailMacOS(albumId: id, albumName: name, coverArtId: coverArtId)
                case .playlistById(let id, let name, let coverArtId, _):
                    PlaylistDetailMacOS(playlistId: id, name: name, coverArtId: coverArtId)
                case .offlineAlbum(let album):
                    AlbumDetailMacOS(albumId: album.albumId, albumName: album.albumName, coverArtId: album.coverArtId)
                case .offlineArtist(let artist):
                    OfflineArtistAlbumsView(artist: artist)
                case .artistById(let id, let name, let coverArtId):
                    ArtistDetailMacOS(artistId: id, artistName: name, coverArtId: coverArtId)
                case .artistBestOf(let id, let name, let coverArtId):
                    ArtistBestOfView(artistId: id, artistName: name, coverArtId: coverArtId)
                case .libraryFavorites:
                    // Строка «Любимое · N из M» в «Загрузках».
                    FavoritesView()
                case .libraryDownloads:
                    DownloadedView()
                default:
                    EmptyView()
                }
            }
        }
    }

    @ViewBuilder
    private func detailView(for destination: SidebarDestination) -> some View {
        switch destination {
        case .section(let section):
            sectionView(for: section)
        case .pinned(let id):
            pinnedDetail(for: id)
                .id(id)
        }
    }

    @ViewBuilder
    private func sectionView(for section: SidebarSection) -> some View {
        switch section {
        case .wave:
            WaveHome(isShowingWave: isWaveOpen, takesEscape: !isSearchFocused && !isShowingFullPlayer, onBack: closeWave)
        case .home:          HomeView()
        case .radio:         RadioListView()
        case .freshReleases: FreshReleasesSidebarView()
        case .wrapped:       WrappedView()
        case .albums:    AlbumsListView()
        case .artists:   ArtistsListMacOS()
        case .songs:     SongsListView()
        case .playlists: PlaylistListView()
        case .favorites: FavoritesView()
        case .downloads: DownloadedView()
        }
    }

    @ViewBuilder
    private func pinnedDetail(for id: String) -> some View {
        if let ref = pinnedItems.first(where: { $0.id == id }).flatMap(Self.ref)
            ?? openedPin.flatMap({ $0.pinId == id ? $0 : nil }) {
            switch ref.itemType {
            case .album:
                AlbumDetailMacOS(
                    albumId: ref.itemId,
                    albumName: ref.displayName,
                    coverArtId: ref.coverArtId,
                    showBackButton: false
                )
            case .playlist:
                PlaylistDetailMacOS(
                    playlistId: ref.itemId,
                    name: ref.displayName,
                    coverArtId: ref.coverArtId,
                    showBackButton: false
                )
            }
        } else {
            ContentUnavailableView("Item not found", systemImage: "pin.slash")
        }
    }
}

// MARK: - Fresh Releases sidebar wrapper

private struct FreshReleasesSidebarView: View {
    @Environment(\.appContainer) private var container
    @State private var vm: AllFreshReleasesViewModel?

    var body: some View {
        Group {
            if let vm {
                AllFreshReleasesView(vm: vm)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: container?.serverState.activeServer?.id) {
            guard let container else { return }
            if vm == nil {
                vm = AllFreshReleasesViewModel(recommendationService: container.recommendationService)
            }
            await vm?.loadReleases()
        }
    }
}

// MARK: - Window configurator

/// Поле AppKit, а не `.searchable`: снаружи `NavigationStack` macOS 26.5 его не создаёт, внутри
/// оно было бы у каждой вложенной страницы своё, а `TextField` в тулбаре не слушается `FocusState`.
private struct ToolbarSearchField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isEditing: Bool

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = String(localized: "Search")
        field.delegate = context.coordinator
        // Крестик поля шлёт только действие, без controlTextDidChange.
        field.target = context.coordinator
        field.action = #selector(Coordinator.textChanged)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.onFocus = { isEditing = true }
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Field: NSSearchField {
        var onFocus: () -> Void = {}
        private var focusRequest: AnyCancellable?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusRequest = NotificationCenter.default.publisher(for: .cassetteFocusSearch)
                .sink { [weak self] _ in self?.selectText(nil) }
        }

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted { onFocus() }
            return accepted
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: ToolbarSearchField

        init(parent: ToolbarSearchField) { self.parent = parent }

        @objc func textChanged(_ field: NSSearchField) {
            if parent.text != field.stringValue { parent.text = field.stringValue }
        }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSSearchField { textChanged(field) }
        }

        func controlTextDidEndEditing(_ note: Notification) { parent.isEditing = false }

        /// Esc: сначала стирает набранное, потом отпускает поле.
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation) else { return false }
            if control.stringValue.isEmpty {
                control.window?.makeFirstResponder(nil)
            } else {
                control.stringValue = ""
                parent.text = ""
            }
            return true
        }
    }
}

private struct MainWindowConfigurator: NSViewRepresentable {
    let isFullPlayerVisible: Bool
    /// Высота окна, ниже которой рейка не влезает.
    let minHeight: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            // Сохранённая рамка могла остаться от прежней, меньшей минимальной высоты: окно
            // дорастает вниз, верх стоит на месте, в пределах экрана.
            if window.frame.height < minHeight {
                var frame = window.frame
                frame.origin.y -= minHeight - frame.height
                frame.size.height = minHeight
                if let visible = window.screen?.visibleFrame {
                    frame.origin.y = max(frame.origin.y, visible.minY)
                    frame.size.height = min(frame.height, visible.maxY - frame.origin.y)
                }
                window.setFrame(frame, display: true)
            }
            // titlebarAppearsTransparent must be true unconditionally: on macOS 26 (Liquid Glass)
            // the titlebar material bleeds a frosted-glass overlay into scrolled content when
            // this is false, and no SwiftUI modifier can suppress it. The full-player overlay
            // sets it to true anyway, so keeping it true at all times is consistent.
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = isFullPlayerVisible
        }
    }
}

/// Минимальная высота содержимого главного окна (под полосой тулбара), по рейке.
struct MainWindowMinHeightKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

/// Размер и место главного окна между запусками. Окно SwiftUI не пишет рамку ни по
/// setFrameAutosaveName, ни по saveFrame(usingName:) (проверено: ключ не появляется), своё имя
/// выводит из типа содержимого, которое меняется со сборкой, и перед показом ставит окно по центру.
/// Поэтому рамка хранится тут, в формате и под ключом NSWindow: ставится, как только вид попал
/// в окно, ещё раз, когда окно показано (поверх центровки SwiftUI), и пишется после каждого
/// сдвига и изменения размера показанного окна.
struct MainWindowFrameAutosave: NSViewRepresentable {
    static let storageName = "NSWindow Frame CassetteMainWindow"

    func makeNSView(context: Context) -> NSView { Keeper() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Keeper: NSView {
        private weak var tracked: NSWindow?
        /// Сохранённая рамка, которую ещё надо поставить показанному окну.
        private var pending: String?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window !== tracked else { return }
            observers.forEach(NotificationCenter.default.removeObserver)
            tracked = window
            pending = UserDefaults.standard.string(forKey: MainWindowFrameAutosave.storageName)
            // До показа: первый кадр уже нужного размера.
            if let pending { window.setFrame(from: pending) }
            let names = [NSWindow.didResizeNotification, NSWindow.didMoveNotification,
                         NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification]
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                    MainActor.assumeIsolated { self?.windowChanged(note) }
                }
            }
        }

        private func windowChanged(_ note: Notification) {
            // Пока окно не показано, его ставит SwiftUI: это не выбор пользователя.
            guard let window = note.object as? NSWindow, window.isVisible else { return }
            if let saved = pending {
                pending = nil
                window.setFrame(from: saved)
            }
            UserDefaults.standard.set(window.frameDescriptor, forKey: MainWindowFrameAutosave.storageName)
        }

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }
    }
}
#endif
