// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

#if os(macOS)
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
    @FocusState private var isSearchFocused: Bool
    @State private var isShowingFullPlayer = false
    @State private var navigationPath = NavigationPath()
    @State private var rail = RailModel()
    /// Высота полосы тулбара: кнопка раскрытия рейки встаёт не выше неё, там клики забирает окно.
    @State private var toolbarHeight: CGFloat = 0

    var body: some View {
        railHandlers(navigationHandlers(commandHandlers(mainContent)))
    }

    /// Контент начинается справа от рейки через тот же зазор и едет вместе с ней.
    private var contentLeading: CGFloat {
        CassetteRailLayout.windowInset + rail.width + CassetteRailLayout.contentGap
    }

    /// На Волне своя сцена и свои кнопки: полосы плеера там нет.
    private var isOnWave: Bool {
        searchQuery.isEmpty && selection == .section(.wave)
    }

    private var railToggleTop: CGFloat {
        max(CassetteRailLayout.toggleTop, toolbarHeight - CassetteRailLayout.windowInset)
    }

    private var mainContent: some View {
        ZStack(alignment: .topLeading) {
            MainWindowConfigurator(isFullPlayerVisible: isShowingFullPlayer)
                .frame(width: 0, height: 0)

            contentArea
                .padding(.leading, contentLeading)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { toolbarHeight = $0 }

            RailView(
                model: rail,
                selection: selection,
                pinnedItems: pinnedItems,
                toggleTop: railToggleTop,
                onSelect: select
            )
            .padding([.leading, .top, .bottom], CassetteRailLayout.windowInset)
            .ignoresSafeArea()

            if isShowingFullPlayer {
                FullPlayerExpandedView(isPresented: $isShowingFullPlayer)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                    .zIndex(1)
                    .toolbar(.hidden, for: .windowToolbar)
            }
        }
        .frame(minWidth: 1100, minHeight: 500)
        .toolbar { railToolbarSpacer }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .searchable(text: $searchQuery, placement: .toolbar)
        .searchFocused($isSearchFocused)
        .onChange(of: selection) { _, _ in
            if isShowingFullPlayer { withAnimation { isShowingFullPlayer = false } }
        }
    }

    private var contentArea: some View {
        detailContent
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

    // MARK: - Rail

    /// Выбор раздела или закреплённого начинает его с корня: без старого поиска и вложенных страниц.
    private func select(_ destination: SidebarDestination) {
        if case .pinned(let id) = destination {
            openedPin = pinnedItems.first { $0.id == id }.flatMap(Self.ref)
        }
        searchQuery = ""
        navigationPath = NavigationPath()
        selection = destination
    }

    /// Клик по полосе плеера: играет Волна — к ней, иначе полный плеер.
    private func openNowPlaying() {
        if container?.waveModel.isPlayingWave == true {
            select(.section(.wave))
        } else {
            withAnimation { isShowingFullPlayer = true }
        }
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
            .onReceive(NotificationCenter.default.publisher(for: .cassetteFocusSearch)) { _ in
                isSearchFocused = true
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
    /// player surfaces come and go — and it tells them afterwards rather than letting each one
    /// guess when its own copy of the flag went stale.
    private func toggleCurrentTrackFavorite() async {
        guard let container, let track = container.playerState.currentTrack else { return }
        let isFavorite = container.favoritesService.isFavorite(itemType: .song, itemId: track.id)
        do {
            if isFavorite {
                try await container.favoritesService.unstar(itemType: .song, itemId: track.id)
            } else {
                try await container.favoritesService.star(itemType: .song, itemId: track.id)
            }
            NotificationCenter.default.post(name: .cassetteFavoriteDidChange, object: nil)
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
        case .wave:          WaveScreen()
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

private struct MainWindowConfigurator: NSViewRepresentable {
    let isFullPlayerVisible: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.setFrameAutosaveName("CassetteMainWindow")
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            // titlebarAppearsTransparent must be true unconditionally: on macOS 26 (Liquid Glass)
            // the titlebar material bleeds a frosted-glass overlay into scrolled content when
            // this is false, and no SwiftUI modifier can suppress it. The full-player overlay
            // sets it to true anyway, so keeping it true at all times is consistent.
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = isFullPlayerVisible
        }
    }
}
#endif
