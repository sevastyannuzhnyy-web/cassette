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
    @State private var selectedTab: AppTab = .wave
    @State private var showingFullPlayer = false
    @State private var showingCourseSheet = false
    @Namespace private var playerZoom
    private let fullPlayerZoomID = "full-player"

    private enum AppTab: Hashable {
        case wave, home, discover, search
        case playlists, albums, artists, songs, favorites, downloads
    }

    #if os(iOS)
    /// The sidebar layout is an iPad layout. Keyed on the idiom rather than the size class: an
    /// iPhone Pro Max in landscape reports a regular width too, and the idiom never changes at
    /// runtime, so the tab structure is never rebuilt under a live navigation stack.
    @MainActor private static var usesSidebarLayout: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
    #endif

    private var hasTrack: Bool {
        container?.playerState.currentTrack != nil || container?.playerState.isLiveStream == true
    }

    #if os(iOS)
    /// Вкладка «Волна» на iPhone: она сама плеер, мини-плеера над таббаром нет.
    private var isPhoneWaveTab: Bool {
        selectedTab == .wave && !Self.usesSidebarLayout
    }

    /// На вкладке «Волна» у iPhone вместо мини-плеера плашка «Курс» (видна и без трека), если курс живёт в ней.
    private var showsCoursePlaque: Bool {
        isPhoneWaveTab && WaveBlockVariant.current == .a
    }

    private var showsMiniPlayer: Bool {
        hasTrack && !isPhoneWaveTab
    }

    /// Волна играет на вкладке «Волна»: под кнопками громкость и ряд инструментов, тост встаёт сверху.
    private var toastAtTop: Bool {
        isPhoneWaveTab && container?.waveModel.isPlayingWave == true
    }
    #endif

    #if os(iOS)
    /// Вкладка «Волна» без мини-плеера: строка того, что играет не из волны, открывает плеер сама.
    private var fullPlayerLink: WaveFullPlayerLink {
        WaveFullPlayerLink(open: { showingFullPlayer = true }, zoomID: fullPlayerZoomID, zoom: playerZoom)
    }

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
                .preference(key: ToastAboveCoursePlaqueKey.self, value: showsCoursePlaque)
                .preference(key: ToastAtTopKey.self, value: toastAtTop)
                .bottomAccessory(isEnabled: showsCoursePlaque || showsMiniPlayer) {
                    if showsCoursePlaque {
                        WaveCourseAccessoryHost { showingCourseSheet = true }
                    } else if showsMiniPlayer {
                        MiniPlayerAccessoryView(showingFullPlayer: $showingFullPlayer)
                            .environment(\.colorScheme, colorScheme)
                            .cassetteMatchedTransitionSource(id: fullPlayerZoomID, in: playerZoom)
                    }
                }
                .sheet(isPresented: $showingCourseSheet) {
                    WaveCourseSheetHost()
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
                .preference(key: ToastAboveCoursePlaqueKey.self, value: showsCoursePlaque)
                .preference(key: ToastAtTopKey.self, value: toastAtTop)
                .safeAreaInset(edge: .bottom) {
                    if showsCoursePlaque {
                        WaveCourseAccessoryHost { showingCourseSheet = true }
                            .frame(height: 52)
                            .background(.ultraThinMaterial, in: Capsule())
                            .environment(\.colorScheme, .dark)
                            .padding(.horizontal, CassetteSpacing.l)
                            .padding(.bottom, CassetteSpacing.legacyTabBarHeight + CassetteSpacing.xs)
                    } else if showsMiniPlayer {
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
                .sheet(isPresented: $showingCourseSheet) {
                    WaveCourseSheetHost()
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
        } else if WaveBlockVariant.current == .c {
            NavigationStack {
                WaveScreen()
                    .modifier(WaveCourseToolbar { showingCourseSheet = true })
            }
            .environment(\.openWaveCourse, { showingCourseSheet = true })
            .environment(\.openFullPlayer, fullPlayerLink)
        } else {
            WaveScreen()
                .environment(\.openWaveCourse, { showingCourseSheet = true })
                .environment(\.openFullPlayer, fullPlayerLink)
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
                NavigationStack {
                    DiscoverView()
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
                .searchable(text: $searchText, prompt: "Artists, albums, songs\u{2026}")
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
        .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToArtist)) { note in
            guard let id   = note.userInfo?["artistId"]   as? String,
                  let name = note.userInfo?["artistName"] as? String else { return }
            let coverArtId = note.userInfo?["coverArtId"] as? String
            showingFullPlayer = false
            selectedTab = .home
            homePath.append(HomeDestination.artistById(id: id, name: name, coverArtId: coverArtId))
        }
        .onReceive(NotificationCenter.default.publisher(for: .cassetteNavigateToPlaylist)) { note in
            guard let id   = note.userInfo?["playlistId"] as? String,
                  let name = note.userInfo?["name"]       as? String else { return }
            let coverArtId = note.userInfo?["coverArtId"] as? String
            showingFullPlayer = false
            selectedTab = .home
            homePath.append(HomeDestination.playlistById(id: id, name: name, coverArtId: coverArtId, hasZoomSource: false))
        }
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
