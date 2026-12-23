// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

struct MainTabView: View {
    @Environment(\.appContainer) private var container
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var searchText = ""
    @State private var searchPath = NavigationPath()
    @State private var homePath = NavigationPath()
    @State private var wavePath = NavigationPath()
    @State private var discoverPath = NavigationPath()
    @State private var lastPlayerLink: PlayerLink?
    @State private var selectedTab: AppTab = .wave
    @State private var showingFullPlayer = false
    @Namespace private var playerZoom
    private let fullPlayerZoomID = "full-player"

    enum AppTab: Hashable {
        case wave, home, discover, search
        case playlists, albums, artists, songs, favorites, downloads
    }

    /// Экран, открытый из плеера, и стек сразу после него.
    struct PlayerLink: Equatable {
        let destination: HomeDestination
        let pathAfter: NavigationPath
    }

    #if os(iOS)
    /// The sidebar layout is an iPad layout. Keyed on the idiom rather than the size class: an
    /// iPhone Pro Max in landscape reports a regular width too, and the idiom never changes at
    /// runtime, so the tab structure is never rebuilt under a live navigation stack.
    @MainActor private static var usesSidebarLayout: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// На iPad система прячет поле за лупу, и вкладка «Поиск» открывается пустой.
    @MainActor private static var searchPlacement: SearchFieldPlacement {
        usesSidebarLayout ? .navigationBarDrawer(displayMode: .always) : .automatic
    }
    #else
    private static let searchPlacement = SearchFieldPlacement.automatic
    #endif

    private var hasTrack: Bool {
        // Not currentTrack: reading it here rebuilt the accessory on every song change and cut its transition.
        container?.playerState.hasNowPlaying == true
    }

    #if os(iOS)
    /// iPhone: плеер в виде волны для любого источника; радио и iPad — прежний FullPlayerView.
    @ViewBuilder
    private var fullPlayer: some View {
        if !Self.usesSidebarLayout, container?.playerState.isLiveStream != true {
            PhonePlayerView()
        } else {
            FullPlayerView()
        }
    }
    #endif

    var body: some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            tabs
                .tabBarMinimizeBehavior(.onScrollDown)
                .bottomAccessory(isEnabled: hasTrack) {
                    MiniPlayerAccessoryView(showingFullPlayer: $showingFullPlayer)
                        // The glass flips light or dark with the page and the text cannot follow it reliably:
                        // the text keeps the app's scheme, and this tint keeps it readable on either glass.
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemBackground).opacity(0.45), in: Capsule())
                        .environment(\.colorScheme, colorScheme)
                        .cassetteMatchedTransitionSource(id: fullPlayerZoomID, in: playerZoom)
                }
                .fullScreenCover(isPresented: $showingFullPlayer) {
                    fullPlayer
                        .cassetteZoomTransition(sourceID: fullPlayerZoomID, in: playerZoom)
                }
        } else {
            // iOS 18: no tabViewBottomAccessory API. Float the mini player above the
            // tab bar via a bottom safe-area inset, supplying the material background
            // the accessory container would otherwise provide (glass falls back to
            // .ultraThinMaterial pre-26). The zoom transition stays — it's iOS 18+.
            tabs
                .safeAreaInset(edge: .bottom) {
                    if hasTrack {
                        MiniPlayerAccessoryView(showingFullPlayer: $showingFullPlayer)
                            .environment(\.colorScheme, colorScheme)
                            .cassetteMatchedTransitionSource(id: fullPlayerZoomID, in: playerZoom)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: CassetteCornerRadius.large))
                            .clipShape(RoundedRectangle(cornerRadius: CassetteCornerRadius.large))
                            .overlay {
                                RoundedRectangle(cornerRadius: CassetteCornerRadius.large)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                            }
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                            .padding(.horizontal, CassetteSpacing.s)
                            // Lift clear of the tab bar (safeAreaInset draws over it), plus a small gap.
                            .padding(.bottom, horizontalSizeClass == .compact
                                     ? CassetteSpacing.legacyTabBarHeight + CassetteSpacing.xs
                                     : CassetteSpacing.xs)
                    }
                }
                .fullScreenCover(isPresented: $showingFullPlayer) {
                    fullPlayer
                        .cassetteZoomTransition(sourceID: fullPlayerZoomID, in: playerZoom)
                }
        }
        #else
        tabs
            .safeAreaInset(edge: .bottom) {
                if hasTrack { MiniPlayerAccessoryView(showingFullPlayer: $showingFullPlayer) }
            }
            .sheet(isPresented: $showingFullPlayer) {
                FullPlayerView()
            }
        #endif
    }

    @ViewBuilder
    private var waveTab: some View {
        #if os(iOS)
        if Self.usesSidebarLayout {
            WaveScreen()
        } else {
            // iPhone: «Что включить?», тап по треку включает волну от него; плеер в мини-плеере.
            NavigationStack(path: $wavePath) {
                WavePicksScreen()
                    .navigationDestination(for: HomeDestination.self) { destination in
                        HomeDestinationView(destination: destination)
                    }
            }
        }
        #else
        WaveScreen()
        #endif
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            Tab(value: AppTab.wave) {
                waveTab
            } label: {
                Label { Text(verbatim: "Волна") } icon: { Image(systemName: "waveform") }
            }

            Tab(value: AppTab.home) {
                NavigationStack(path: $homePath) {
                    HomeView()
                }
            } label: {
                Label { Text(verbatim: "Главная") } icon: { Image(systemName: "house.fill") }
            }

            Tab(value: AppTab.discover) {
                NavigationStack(path: $discoverPath) {
                    #if os(iOS)
                    DiscoverView()
                        .navigationDestination(for: HomeDestination.self) { destination in
                            HomeDestinationView(destination: destination)
                        }
                    #else
                    DiscoverView()
                    #endif
                }
            } label: {
                Label { Text(verbatim: "Обзор") } icon: { Image(systemName: "sparkles") }
            }

            #if os(iOS)
            // iPad only. On iPhone the section has no sidebar to live in, and `.sidebarAdaptable`
            // turns the compact tab bar into a hybrid of the two layouts — the iPhone keeps its
            // plain tab bar and reaches the library from Home, as it did before iPad support.
            if Self.usesSidebarLayout {
                TabSection {
                    Tab(value: AppTab.playlists) {
                        LibraryNavigationView(destination: .libraryPlaylists)
                    } label: {
                        Label { Text(verbatim: "Плейлисты") } icon: { Image(systemName: "music.note.list") }
                    }
                    Tab(value: AppTab.albums) {
                        LibraryNavigationView(destination: .libraryAlbums)
                    } label: {
                        Label { Text(verbatim: "Альбомы") } icon: { Image(systemName: "square.stack") }
                    }
                    Tab(value: AppTab.artists) {
                        LibraryNavigationView(destination: .libraryArtists)
                    } label: {
                        Label { Text(verbatim: "Исполнители") } icon: { Image(systemName: "music.mic") }
                    }
                    Tab(value: AppTab.songs) {
                        LibraryNavigationView(destination: .librarySongs)
                    } label: {
                        Label { Text(verbatim: "Песни") } icon: { Image(systemName: "music.note") }
                    }
                    Tab(value: AppTab.favorites) {
                        LibraryNavigationView(destination: .libraryFavorites)
                    } label: {
                        Label { Text(verbatim: "Любимое") } icon: { Image(systemName: "star.fill") }
                    }
                    Tab(value: AppTab.downloads) {
                        LibraryNavigationView(destination: .libraryDownloads)
                    } label: {
                        Label { Text(verbatim: "Загрузки") } icon: { Image(systemName: "arrow.down.circle.fill") }
                    }
                } header: {
                    Text(verbatim: "Медиатека")
                }
                .defaultVisibility(.hidden, for: .tabBar)
            }
            #endif

            Tab(value: AppTab.search, role: .search) {
                NavigationStack(path: $searchPath) {
                    SearchView(searchQuery: $searchText, path: $searchPath)
                        .navigationTitle("Search")
                }
                .searchable(text: $searchText, placement: Self.searchPlacement, prompt: "Artists, albums, songs\u{2026}")
            }
        }
        #if os(iOS)
        .modifier(SidebarAdaptableTabStyle(isEnabled: Self.usesSidebarLayout))
        #endif
        .accentColor(.cassetteAccent)

        .task(id: container?.serverState.isOnline) {
            guard container?.serverState.isOnline == true else { return }
            try? await container?.favoritesService.syncFromServer()
        }
        .onAppear(perform: openWidgetLink)
        .onReceive(NotificationCenter.default.publisher(for: .cassetteOpenWidgetLink)) { _ in openWidgetLink() }
        .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToArtist)) { note in
            guard let id   = note.userInfo?["artistId"]   as? String,
                  let name = note.userInfo?["artistName"] as? String else { return }
            let coverArtId = note.userInfo?["coverArtId"] as? String
            openFromPlayer(HomeDestination.artistById(id: id, name: name, coverArtId: coverArtId))
        }
        .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToAlbum)) { note in
            guard let id   = note.userInfo?["albumId"]   as? String,
                  let name = note.userInfo?["albumName"] as? String else { return }
            let coverArtId = note.userInfo?["coverArtId"] as? String
            openFromPlayer(HomeDestination.albumById(id: id, name: name, subtitle: note.userInfo?["artist"] as? String ?? "",
                                                     coverArtId: coverArtId, hasZoomSource: false))
        }
        .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToPlaylist)) { note in
            guard let id   = note.userInfo?["playlistId"] as? String,
                  let name = note.userInfo?["name"]       as? String else { return }
            let coverArtId = note.userInfo?["coverArtId"] as? String
            openFromPlayer(HomeDestination.playlistById(id: id, name: name, coverArtId: coverArtId, hasZoomSource: false))
        }
    }

    private func openWidgetLink() {
        guard let item = WidgetLink.take() else { return }
        #if os(iOS)
        // Лист, открытый с вкладки (настройки, вайбы), накрыл бы экран плитки. Свои листы плеер закроет сам.
        if !showingFullPlayer {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
                .first?.dismiss(animated: false)
        }
        #endif
        openFromPlayer(Self.destination(for: item))
    }

    static func destination(for item: SharedPinnedItem) -> HomeDestination {
        let cover = item.coverArtFilename.map { String($0.dropLast(4)) }   // «.jpg»
        return switch item.kind {
        case .album: .albumById(id: item.id, name: item.title, subtitle: item.subtitle ?? "", coverArtId: cover, hasZoomSource: false)
        case .playlist: .playlistById(id: item.id, name: item.title, coverArtId: cover, hasZoomSource: false)
        }
    }

    // MARK: - Переходы из плеера

    private var waveHasStack: Bool {
        #if os(iOS)
        !Self.usesSidebarLayout
        #else
        false
        #endif
    }

    /// Плеер закрывается, экран ложится в стек вкладки, на которой стоял человек.
    private func openFromPlayer(_ destination: HomeDestination) {
        showingFullPlayer = false
        let tab = Self.linkTab(from: selectedTab, waveHasStack: waveHasStack)
        selectedTab = tab
        Self.push(destination, onto: &path(for: tab).wrappedValue, last: &lastPlayerLink)
    }

    private func path(for tab: AppTab) -> Binding<NavigationPath> {
        switch tab {
        case .wave: $wavePath
        case .discover: $discoverPath
        case .search: $searchPath
        default: $homePath
        }
    }

    /// Вкладка, в чей стек ложится экран из плеера: текущая; без своего стека (Волна на iPad и маке,
    /// медиатека iPad) на Главную.
    static func linkTab(from selected: AppTab, waveHasStack: Bool) -> AppTab {
        switch selected {
        case .home, .discover, .search: selected
        case .wave: waveHasStack ? .wave : .home
        default: .home
        }
    }

    /// Второй тап, пока плеер закрывается, приходит вторым уведомлением: тот же экран уже наверху
    /// нетронутого стека, второй такой же не кладётся.
    static func push(_ destination: HomeDestination, onto path: inout NavigationPath, last: inout PlayerLink?) {
        if let last, last.destination == destination, last.pathAfter == path { return }
        path.append(destination)
        last = PlayerLink(destination: destination, pathAfter: path)
    }
}

#if os(iOS)
/// `.sidebarAdaptable` with the sidebar as the default placement on iPad; the system default
/// style everywhere else.
private struct SidebarAdaptableTabStyle: ViewModifier {
    let isEnabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .tabViewStyle(.sidebarAdaptable)
                .defaultAdaptableTabBarPlacement(.sidebar)
        } else {
            content
        }
    }
}

@available(iOS 26.0, *)
private extension View {
    /// Пустой tabViewBottomAccessory всё равно рисует стеклянную капсулу над таб-баром;
    /// с iOS 26.1 её можно убрать, когда показывать нечего.
    @ViewBuilder
    func bottomAccessory<Accessory: View>(isEnabled: Bool, @ViewBuilder content: () -> Accessory) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isEnabled, content: content)
        } else {
            tabViewBottomAccessory(content: content)
        }
    }
}

private struct LibraryNavigationView: View {
    let destination: HomeDestination
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            HomeDestinationView(destination: destination)
                .navigationDestination(for: HomeDestination.self) { destination in
                    HomeDestinationView(destination: destination)
                }
        }
    }
}
#endif
